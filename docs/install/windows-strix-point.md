# Windows on Strix Point

The Windows release ZIP carries GPU kernels for Strix Halo (`gfx1151`) only. This page covers Strix Point and
Gorgon Point, `gfx1150`: Ryzen AI 9 HX 370, 375 and 470 with a Radeon 880M or 890M. The source and the Linux archive
support that chip already; a Windows package only needs AMD's `gfx1150` SDK.

## Get it

**ZIP.** The [releases of this fork](https://github.com/akari-sora/gufo/releases) hold
`gufo-vX.Y.Z-g<commit>-windows-x86_64-gfx1150.zip` and its sha256. The commit is the one of this fork it was built from,
a few upstream changes after the release of that number. Extract the whole ZIP and keep `gufo.exe` beside its DLLs and
kernel folders. It contains one model extension, Qwen4-35B-A3B; no model file is included.

```powershell
.\gufo.exe diagnose    # shows the graphics chip and what is missing
```

**Build it yourself.** With Visual Studio 2022 (Desktop development with C++), Git, Python 3 and Rust from
[rustup](https://rustup.rs):

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows\build-strix-point.ps1 -Work D:\gufo-build
```

The script fetches AMD's SDK and XRT and checks both by sha256, takes one fixed commit of vcpkg, compiles and writes
the same ZIP. Compilers write source paths into the program, so choose short folders without your name in them, and
without spaces; the script stops when the ZIP would contain your Windows account or computer name. The compile took 15
minutes with three jobs on an HX 370; the first run also builds vcpkg's libraries. `-Extensions "*"` builds every
model.

## Run

```powershell
.\gufo.exe serve --host 127.0.0.1 --port 8080 llm --model D:\models\<model>.gguf `
  --dflash-model D:\models\Qwen4-35B-A3B-DFlash2-Q4_K_M.gguf `
  --context 73728 --sessions 2 --cache-ram-bytes 536870912 --cache-ram-reserve-bytes 1073741824
```

The model files are listed on the [Qwen4-35B-A3B page](../models/qwen4-35b-a3b.md#files).

### Memory on a 64 GiB machine

Windows gives the graphics chip about half of the RAM beside its dedicated memory. With 4 GiB dedicated, the Q4 model
and two 73,728-token sessions took 28 GiB of it and left about 13 GiB to the system.

Session admission keeps 5.5 GiB of RAM for the system. When that refuses the second session, and the machine does
little else, lower it for Gufo:

```powershell
$env:GUFO_HOST_MARGIN_MIB = '2560'    # default 5632, at least 1024
```

### Files from other converters

Gufo reads Q4_K only for the routed experts, so a plain llama.cpp `Q4_K_M` of this model does not load, while Unsloth's
`UD-Q4_K_XL` layout does. A `Q4_K_M` file can be made loadable without changing its experts:

```sh
python tools/models/qwen4_35b_a3b/regrade_q4km.py model-Q4_K_M.gguf https://huggingface.co/<publisher>/<repo>/resolve/<commit>/model-Q8_0.gguf model-gufo.gguf
```

It keeps the experts, the n-gram table and the BF16 layers, and takes the other quantized layers (2.6 GB) from the same
publisher's Q8_0 file. The experts' Q4_K down projections are stored as Q5_K with the same codes and scales: every
weight keeps its exact value, and the prompt kernel that has no Q4_K variant can read them. On the machine below that
raised prompt reading from 605 to 720 tokens per second.

## Measured

One Ryzen AI 9 HX 370 handheld with a Radeon 890M, 64 GiB, Windows 11 25H2, on December 31, 2026. Qwen4-35B-A3B,
thinking off, 200 output tokens per answer, two 73,728-token sessions, tokens per second. The same prompts went to
llama.cpp b13710 (Vulkan, `Q4_K_M`, with its MTP drafter) and to Gufo 0.46.0 with DFlash2 (the same `Q4_K_M`, made
loadable as above):

| | llama.cpp Vulkan | Gufo, DFlash2 |
| --- | ---: | ---: |
| Reading a 2K prompt | about 230 | 720 |
| Writing code, one user | about 21 | 51 |
| Writing chat, one user | about 20 | 36 |
| Writing chat, two users, each | | 28 |
| First token, 2K prompt | about 9 s | 2.9 s |

llama.cpp: median of five runs. Gufo: one to two runs, so read differences under 10 % as noise. Two 60,000-token
prompts at once were read at 750 to 810 tokens per second. After a prompt of 12,000 tokens the next turn read 17 new
tokens and answered in 0.4 s.