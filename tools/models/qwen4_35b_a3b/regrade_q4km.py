#!/usr/bin/env python3
"""Make a llama.cpp Q4_K_M file of Qwen4-35B-A3B loadable by Gufo without changing its experts.

Gufo's kernels read Q4_K only for the routed experts. Every other quantized layer is taken from the publisher's own Q8_0 file
of the same model (higher precision, 2.6 GB fetched by byte range). The n-gram table, the Q6_K experts and all BF16/F32 layers
stay byte for byte what they were. The experts' Q4_K down projections are stored as Q5_K: the same scales, the same codes and a
fifth bit of zero, so every weight keeps its exact value; Gufo's fast prompt kernel has no Q4_K variant.
Take both files from one publisher and one revision: the comparison finds another model, but not a close variant that left
the unquantized layers as they were. Standard library only.  usage: regrade_q4km.py Q4_FILE Q8_URL OUT_FILE"""
import concurrent.futures as cf, hashlib, json, os, re, struct, subprocess, sys, tempfile
BLOCK = {0: (1, 4), 1: (1, 2), 6: (32, 22), 8: (32, 34), 12: (256, 144), 13: (256, 176), 14: (256, 210), 30: (1, 2)}  # ggml type: (values, bytes)
FIXED = {4: 4, 5: 4, 6: 4, 0: 1, 1: 1, 2: 2, 3: 2, 7: 1, 10: 8, 11: 8, 12: 8}


def parse(b):
    """(raw key-value bytes, number of keys, alignment, [name, dims, type, offset, size], start of data)"""
    p = 24
    if b[:4] != b"GGUF":
        raise ValueError("not a GGUF file")
    version, nt, nk = struct.unpack_from("<IQQ", b, 4)
    align = 32

    def text(p):
        n, = struct.unpack_from("<Q", b, p)
        if p + 8 + n > len(b):
            raise struct.error("short")
        return bytes(b[p + 8:p + 8 + n]), p + 8 + n

    def skip(t, p):
        if t == 8:
            return text(p)[1]
        if t == 9:
            e, n = struct.unpack_from("<IQ", b, p)
            p += 12
            if e in FIXED:
                return p + FIXED[e] * n
            for _ in range(n):
                p = skip(e, p)
            return p
        return p + FIXED[t]
    for _ in range(nk):
        k, p = text(p)
        t, = struct.unpack_from("<I", b, p)
        if k == b"general.alignment":
            align, = struct.unpack_from("<I", b, p + 4)
        p = skip(t, p + 4)
    kv, ts = bytes(b[24:p]), []
    for _ in range(nt):
        name, p = text(p)
        nd, = struct.unpack_from("<I", b, p)
        dims = struct.unpack_from(f"<{nd}Q", b, p + 4)
        t, off = struct.unpack_from("<IQ", b, p + 4 + 8 * nd)
        p += 16 + 8 * nd
        n = 1
        for d in dims:
            n *= d
        v, s = BLOCK[t]
        ts.append([name.decode(), dims, t, off, n // v * s])
    return kv, nk, align, ts, (p + align - 1) // align * align


def q4k_as_q5k(b):
    """Blocks of 144 bytes (d, dmin, 12 bytes of scales, 128 of codes) to 176 (32 bytes of fifth bits, all zero, before the codes)."""
    out = bytearray(len(b) // 144 * 176)
    for k in range(144):
        out[k + (32 if k >= 16 else 0)::176] = b[k::144]
    return bytes(out)


def fetch(url, a, n):
    for _ in range(8):
        r = subprocess.run(["curl", "-q", "-sSfL", "--proto", "=https", "-m", "170", "--speed-limit", "100000", "--speed-time", "20", "-r", f"{a}-{a + n - 1}", url], capture_output=True)
        if r.returncode == 0 and len(r.stdout) == n:
            return r.stdout
    raise OSError(f"range {a}+{n}: {r.stderr[:200]}")


def main(src, url, out):
    f = open(src, "rb")
    kv, nk, align, ts, base = parse(f.read(64 << 20))
    for n in (32 << 20, 64 << 20):
        try:
            _, _, _, t8, base8 = parse(fetch(url, 0, n))
            break
        except struct.error:
            pass
    else:
        sys.exit("the header of the Q8_0 file is larger than 64 MiB")
    q8 = {t[0]: t for t in t8}
    if [(t[0], t[1]) for t in ts] != [(t[0], t[1]) for t in t8]:
        sys.exit("the two files do not hold the same layers")
    keep = lambda t: t[2] in (0, 1, 30) or "_exps." in t[0] or t[0] == "per_layer_token_embd.weight"
    take = [t for t in ts if not keep(t)]
    if any(q8[t[0]][2] != 8 for t in take):
        sys.exit("a layer to take is not Q8_0")
    tmp = tempfile.TemporaryDirectory(dir=os.path.dirname(os.path.abspath(out)))
    path = lambda name: os.path.join(tmp.name, re.sub(r"[^\w.]", "_", name))

    def get(t):
        x = q8[t[0]]
        with open(path(t[0]), "wb") as g:
            for a in range(0, x[4], 32 << 20):
                g.write(fetch(url, base8 + x[3] + a, min(32 << 20, x[4] - a)))
    # Do both files hold the same model? Every small unquantized layer and each 40th large one have to be equal byte for byte.
    plain = [t for t in ts if t[2] in (0, 1, 30) and t[0] != "per_layer_token_embd.weight"]
    same = [t for t in plain if t[4] <= 1 << 20] + [t for t in plain if t[4] > 1 << 20][::40]
    if not same:
        sys.exit("no unquantized layer to compare: cannot tell whether both files hold the same model")

    def equal(t):
        x = q8[t[0]]
        with open(src, "rb") as g:
            g.seek(base + t[3])
            return x[2] == t[2] and all(fetch(url, base8 + x[3] + a, n) == g.read(n) for a in range(0, t[4], 32 << 20) for n in [min(32 << 20, t[4] - a)])
    with cf.ThreadPoolExecutor(8) as ex:
        for t, ok in zip(same, ex.map(equal, same)):
            if not ok:
                sys.exit(f"{t[0]} differs: not the same model")
        list(ex.map(get, take))
    names, off, infos = {t[0] for t in take}, 0, b""
    wide = {t[0] for t in ts if t[2] == 12 and "ffn_down_exps" in t[0]}
    for t in ts:
        ty, size = (8, q8[t[0]][4]) if t[0] in names else (13, t[4] // 144 * 176) if t[0] in wide else (t[2], t[4])
        e = t[0].encode()
        infos += struct.pack("<Q", len(e)) + e + struct.pack("<I", len(t[1])) + struct.pack(f"<{len(t[1])}Q", *t[1]) + struct.pack("<IQ", ty, off)
        off += (size + align - 1) // align * align
    h = hashlib.sha256()
    with open(out + ".part", "wb") as g:
        def put(b):
            g.write(b)
            h.update(b)
        head = b"GGUF" + struct.pack("<IQQ", 3, len(ts), nk) + kv + infos
        put(head + bytes(-len(head) % align))
        for t in ts:
            size = 0
            with (open(path(t[0]), "rb") if t[0] in names else open(src, "rb")) as r:
                n = q8[t[0]][4] if t[0] in names else t[4]
                if t[0] not in names:
                    r.seek(base + t[3])
                while size < n:
                    b = r.read(min(144 << 17, n - size))
                    if not b:
                        sys.exit("source file too short")
                    put(q4k_as_q5k(b) if t[0] in wide else b)
                    size += len(b)
            put(bytes(-g.tell() % align))
    os.replace(out + ".part", out)
    tmp.cleanup()
    print(json.dumps({"out": out, "bytes": os.path.getsize(out), "sha256": h.hexdigest(), "from_q8": len(take), "kept": len(ts) - len(take) - len(wide), "same_values_as_q5k": len(wide), "compared": len(same)}))


if __name__ == "__main__":
    main(*sys.argv[1:])
