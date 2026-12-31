# Recordings: Gufo and llama.cpp on a Radeon 890M

Material for posts and videos. Both engines answered the same two requests on the same machine; every piece of text is stored
with the second at which the engine sent it, so a replay shows the real speed.

- `replay.html`: both answers side by side at the recorded speed; opens without a server. `?scene=code` or `?scene=read2k`,
  `&cpu=2.0` for the run with the clock limit, `&clean` hides the buttons. With `&step`, a renderer calls `at(seconds)` for
  each frame.
- `<scene>-<engine>.json`: engine, setting, token counts, the engine's own speeds, and `pieces` as `[seconds, text]`.
- `build.py`: puts the recordings and `replay.template.html` together again.
- Two finished videos are attached to the [release](https://github.com/akari-sora/gufo/releases/tag/v0.46.0-gfx1150.1).

| December 31, 2026, one run each | llama.cpp b13710, Vulkan, MTP | Gufo, DFlash2 | Gufo, CPU at 2.0 GHz |
| --- | ---: | ---: | ---: |
| `code`: 400 tokens of Python, tokens per second | 25.9 | 52.6 | 62.6 |
| `code`: whole answer | 16.1 s | 8.0 s | 6.8 s |
| `read2k`: reading 2,039 tokens, tokens per second | 268 | 697 | 971 |
| `read2k`: first text | 7.6 s | 2.9 s | 2.1 s |

Machine: OneXPlayer X1 Pro, Ryzen AI 9 HX 370, Radeon 890M, 64 GiB, 30 W, Windows 11 25H2; two other processor cores were
busy in all three runs. Model: Qwen4-35B-A3B, an uncensored variant, `Q4_K_M`, thinking off; for Gufo the same file made
loadable with [the script in this repository](../../install/windows-strix-point.md#files-from-other-converters).

**Please keep to this:** use the numbers of one table together (these, or the ones on the
[install page](../../install/windows-strix-point.md#measured), which were measured earlier that day with more programs running),
say that it is one machine, do not speed up one side of a replay, and credit the engine to the
[Gufo project](https://github.com/gufo-org/gufo). The Radeon 880M was not tested.
