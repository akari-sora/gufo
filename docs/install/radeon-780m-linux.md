# Radeon 780M (gfx1103) on Linux

Ryzen Z1 Extreme, Ryzen 7 7840U / 8840U and relatives. This branch is [pull request #2731](https://github.com/gufo-org/gufo/pull/2731)
(support for the chip, by its author) together with the changes of the branch `windows-gfx1150` and the Qwen4 fast paths opened
for this chip. Upstream does not support it yet.

## Before the first run

1. **Firmware of the graphics scheduler (MES).** With version `0x91` the first long computation ended in `MES failed to respond to
   msg=REMOVE_QUEUE`, `GPU Hang` and a reset. `0x96` repaired it here and in
   [this report](https://github.com/ROCm/TheRock/issues/9253). Look:

   ```sh
   sudo grep MES /sys/kernel/debug/dri/*/amdgpu_firmware_info
   ```

   It is in [linux-firmware](https://gitlab.com/kernel-firmware/linux-firmware) (`amdgpu/gc_11_0_1_*`); check which version your distribution
   ships.
2. **Memory.** Set the graphics memory in the firmware setup to its minimum and let the chip map normal memory instead, here 26.5 GiB
   of 32: kernel argument `ttm.pages_limit=6946816` (pages of 4 KiB).
3. **Power.** `ryzenadj --info` shows the limits that really hold. A handheld may sit at 15 W until its `performance` profile is chosen.

Build [from source](source.md), with `-DCMAKE_HIP_ARCHITECTURES=gfx1103`.

## Measured

A modified ROG Ally (2023): Ryzen Z1 Extreme, memory exchanged for 32 GB LPDDR5X-7500
([sold with 16 GB LPDDR5-6400](https://rog.asus.com/us/gaming-handhelds/rog-ally/rog-ally-2023/spec), which cannot hold this model), liquid metal
under the cooler. Writing waits for the memory, so a machine with slower memory writes more slowly. Kernel 7.2, ROCm 10.1, Qwen4-35B-A3B Q4_K_M with a DFlash2 drafter, one user, real text, new for
every run, timed by the client over HTTP, January 2027. Tokens per second:

| Power | Reading 2K | Reading 8K | Writing code | Writing English |
| --- | ---: | ---: | ---: | ---: |
| 15 W | 485 | 471 | 38 | 30 |
| 20 W | 765 | 735 | 51 | 38 |
| 25 W | 893 | 850 | 55 | 40 |
| 30 W | 938 | 888 | 57 | 40 |
| `performance` profile, 25 W long and 35 W short, six runs and their median | 922 to 1,022 (1,014) | 890 to 954 (922) | 50 to 57 (56) | 32 to 41 (40) |

The kernel ran with `amd_iommu=off`, which this distribution sets by itself; with the normal setting expect less (20 % less reading
speed on a 890M in [gufo issue #558](https://github.com/gufo-org/gufo/issues/558)).

The rows from 15 to 25 W also held the processor at 2.0 GHz, which changed nothing at 30 W. Eight minutes of uninterrupted work,
242,920 tokens read and 8,000 written, ran without a reset at 81 °C at most. Not tested: pictures, several users at once, other
models, the smaller Radeon 740M and 760M.
