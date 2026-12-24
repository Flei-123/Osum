# tools/pulse: gates of the sound server

`/bin/pulsed` (`kernel/app/pulsed`) with real client programs.

| file | job |
|---|---|
| `host.sh <workdir>` | protocol test without QEMU: fake mixer (`host/paaudio.fi`), Debian clients in bubblewrap, about a minute |
| `run.sh <workdir>` | gate `pulse`: OrientOS in QEMU, tones checked in the HDA capture; second boot for recording |
| `guest.sh`, `guest-record.sh` | what runs inside OrientOS |
| `host/clients.sh`, `host/judge.py` | client commands and verdict of the host test |
| `build.sh` | `build_pulsed`, shared with the `fxaudio` and `minecraft` gates |
| `tones.py`, `sdlplay.c` | test tones, their detection, a minimal SDL3 player |

Recording needs its own boot: QEMU's `wav` audio backend has no input side, `none` delivers silence.
Firefox is covered by `tools/fxaudio`, Java/OpenAL (Minecraft) by `tools/minecraft`.
