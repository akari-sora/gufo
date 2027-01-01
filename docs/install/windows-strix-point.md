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

### Give the graphics chip more of the power budget

Processor and graphics chip share one power budget, 30 W on the machine below, and the model alone uses all of it. Every
watt that a busy program or a processor core at 5 GHz takes makes the model slower. A lower clock limit for the processor
costs Gufo nothing: its threads mostly wait for the graphics chip. Two busy cores without a limit drew 27 W here before
any model was loaded.

```powershell
foreach ($n in 'PROCFREQMAX', 'PROCFREQMAX1') { powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR $n 2000 }
powercfg /setactive SCHEME_CURRENT    # MHz, on mains power; the same with 0 removes the limit
```

Measured with two other busy processor cores in the background, the same prompts for every row, two rounds each, tokens
per second. The package drew 29 W in all of them:

| Highest processor clock | Reading 4K prompts | Writing code | Writing chat |
| --- | ---: | ---: | ---: |
| no limit | 797 | 50 | 31 |
| 2.8 GHz | 861 | 56 | 35 |
| 2.4 GHz | 944 | 58 | 34 |
| 2.0 GHz | 1,006 | 57 | 35 |
| 1.6 GHz | 1,013 | 55 | 35 |

Without the background work the limit still helped: 2.0 GHz raised `gufo bench` at 2K from 963 to 1,113. Efficiency
mode (EcoQoS) or the small cores for `gufo.exe` alone changed nothing, because other programs take the power. The
desktop is slower while the limit is set, so set it only while the model answers.

### The word table on the SSD

Qwen4-35B-A3B looks words up in a 14 GB table that stays in the file (the n-gram table). An 8K prompt reads about 90,000
rows of 88 bytes from it. Once Windows has those parts cached this costs nothing; after a restart, or after other programs
have read a lot, they come from the SSD.

Since commit `1709de9` the rows of a prompt that are not cached are requested together, in single 4 KB pages. Before, each of them
read 64 KB. Same machine, processor at 2.0 GHz, the table dropped from the cache before every start, old-new-new-old,
tokens per second:

| Table not cached | Before | Now |
| --- | ---: | ---: |
| Reading 2K | 591, 600 | 884, 888 |
| Reading 8K | 914, 927 | 961, 959 |
| Read from the SSD, whole run | 6.2 GB | 0.55 GB |

Do not start Gufo from the Task Scheduler with its default settings. Priority 7, the default, also gives a program low disk
priority: random reads on this SSD fell from 31,000 to 3,800 per second, and reading prompts from about 900 to between 14 and
350 tokens per second while the table was not cached. Use priority 5:

```powershell
$t = Get-ScheduledTask -TaskName '<your task>'; $t.Settings.Priority = 5; Set-ScheduledTask -InputObject $t
```

### Memory that Windows itself holds

- On Copilot+ PCs the service `WSAIFabricSvc` loads Microsoft's own language model a few minutes after each start and
  kept 2.4 GB of graphics memory. If you do not use those features:
  `Stop-Service WSAIFabricSvc -Force; Set-Service WSAIFabricSvc -StartupType Disabled` (as administrator).
- Windows 11 25H2 can [lose kernel memory over days](https://learn.microsoft.com/en-us/answers/questions/5966064/windows-11-25h2-kernel-pool-leak-fmfn-and-file-all).
  Here the kernel pools held 12 GB after 11 days and 1.8 GB after a restart, which is the only cure so far. Look at "Paged
  pool" and "Non-paged pool" in Task Manager, Performance, Memory.
- `--cache-disk` keeps conversations in tens of thousands of small files. With two busy sessions Windows Defender spent 0.6
  to 1.4 processor cores on them, and the SSD took 9 to 28 MB per second. With `--cache-ram-bytes 8589934592
  --cache-ram-reserve-bytes 6442450944` and no `--cache-disk`, Defender used 0.04 cores, nothing was written, and later
  turns of three 57,000-token conversations took 1.6 s instead of 2 to 3 s. After a restart of the server, conversations
  are read anew.
- WSL keeps up to half of the RAM. `memory=12GB` under `[wsl2]` in `%UserProfile%\.wslconfig` limits it.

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

No clock limit; two other processor cores were busy while Gufo was measured. llama.cpp: median of five runs. Gufo: one to two runs, so read differences under 10 % as noise. Two 60,000-token
prompts at once were read at 750 to 810 tokens per second. After a prompt of 12,000 tokens the next turn read 17 new
tokens and answered in 0.4 s.

Recorded later that day, after a restart and with fewer programs running: llama.cpp read the 2K prompt at 268 and wrote code
at 26 tokens per second, Gufo at 697 and 53, and with the processor limited to 2.0 GHz at 971 and 63. The
[recordings](../media/windows-strix-point/README.md) replay both engines at their real speed.

### Real documents, timed by the client

The figures above are from the first package. On January 1, 2027 this branch was measured with the requests other
projects use: Loom's documents and essay prompt, and shifter-gfx11's code and prose prompts. Same machine and model file,
one 40,960-token session, processor limited to 2.0 GHz, two passes, tokens per second as the client sees them. The
drafter was [incoai's DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) in
[foobarbif's Q4_K_M conversion](https://huggingface.co/foobarbif/incoai-Qwen4-35B-A3B-DFlash2-GGUF).

| | This branch | Loom 0.3.0, DFlash2 / MTP | shifter-gfx11, about 2.5 bits, 35 W |
| --- | ---: | ---: | ---: |
| Reading 2K | 1,008 | 1,123 / 1,107 | |
| Reading 8K | 1,032 | 1,178 / 1,099 | |
| Reading 16K | 991 | 1,129 | 1,062 |
| Reading 32K | 963 | 1,090 | 1,061 |
| Writing an essay | 36.4 | 33.7 / 44.1 | |
| Writing after a 2K document | 37.4 | 25.2 / 42.0 | |
| Writing code, shifter's prompts | 48.1 | | 64.6 |
| Writing prose, shifter's prompts | 34.5 | | 55.3 |

Loom's and shifter's figures are their own, from other machines. Reading and the essay are medians, shifter's prompts
means of 24 answers. Answers differ a lot: code ran from 32 to 60. Another program kept one processor core busy during
the second pass.

Against the first package, in turns on the same machine with the same prompts, this branch wrote 8 to 13 % faster and
read 4 % faster, and all 28 answers were the same text.

### `gufo bench`, and why its figure is higher

`gufo bench -p … -r 2` with the first package, processor limited to 2.0 GHz, tokens per second:

| Prompt length | 1K | 2K | 4K | 8K | 16K | 32K |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Reading, no drafter | 1,037 | 1,113 | 1,113 | 1,055 | 1,024 | |
| Reading, DFlash2 loaded | 998 | 1,088 | 1,106 | 1,059 | 1,018 | 983 |

**Do not compare these with the table above.** The benchmark repeats one short text, so its tokens need fewer different
experts than a document does. The same engine read a real 2K text at 993 in the same benchmark, 11 % slower. An earlier
version of this page set the 1,113 beside Loom's 1,123; that was not a fair comparison.

What others report for Qwen4-35B-A3B on the same chip, in their own words and on their own machines:

| Project | Model file | Reading | Writing |
| --- | --- | --- | --- |
| [Strycast](https://github.com/slimsami/strycast#strix-point-gfx1150), Linux, graphics chip | UD-Q4_K_XL | 1,049 at 2K, 1,027 at 8K | 21 without, 29 with a drafter |
| Loom 0.3.0 packages, Linux, graphics chip: [with DFlash2](https://huggingface.co/tektyman/Qwen4-35B-A3B-DFlash2-Loom-890M), [with MTP](https://huggingface.co/tektyman/Qwen4-35B-A3B-Loom-890M) | Q4_K_M | 1,039 at 1K, 1,123 at 2K, 1,178 at 8K, 1,129 at 16K, 1,090 at 32K, timed by the client | an essay: 34 with DFlash2, 44 with MTP |
| [FastFlowLM](https://github.com/ROCm/FastFlowLM/pull/1686), Linux, NPU of an HX 370 | its own format (Q4NX) | 1,075 at 1K, **1,350 at 2K**, 1,101 at 4K | 23 to 30 with DFlash2 |
| FastFlowLM 1.0.18, Windows, NPU of this machine, timed by us | Q4NX, converted by us | 640 and 716 at 2K, 561 and 552 at 8K, at 17 to 20 W | 13 without a drafter |
| [shifter-gfx11](https://github.com/noguerol/shifter-gfx11), Linux, graphics chip, 35 W | 2.5 bits per expert weight on average | 975 at 4K, 1,062 at 16K | 65 code, 55 prose |

Loom reads documents 10 to 12 % faster than this branch. With MTP it also writes ordinary text faster; against Loom with
DFlash2, the same kind of drafter, this branch writes faster. shifter writes code and prose faster, from a much smaller
file and at 35 W. The 63 tokens per second in this page's recordings are one prompt of our own and no comparison with
shifter's figure. FastFlowLM's first row is the linked pull request's HX 370; other published FastFlowLM figures come from a
larger chip, the Ryzen AI Max+ 395. Memory speed, power limit, model file and version differ between the rows: they show the class, not a ranking.
