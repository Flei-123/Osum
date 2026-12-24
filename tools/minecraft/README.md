# tools/minecraft

What Minecraft Java needs from the system, tested without an account and without the game itself:
Mojang's own Java runtime and LWJGL libraries for the latest release run the Java probes of the
`linuxcompat` gate (the glibc side), then draw into an SDL window with OpenGL 3.3, open an OpenAL
device and receive keyboard and mouse input.

Run: `/root/jarvis/bin/heavy bash tools/minecraft/run.sh <workdir outside the repo>` (needs network).

| file | job |
|---|---|
| `run.sh` | host side: download, build the guest root, boot QEMU, verdict |
| `fetch_mojang.py` | Java runtime and LWJGL from Mojang's public manifests, SHA-1 checked |
| `gl-seeds.tsv` | Mesa OpenGL/EGL on top of the shared glibc runtime (`../foreignapps/runtime/tree.py`) |
| `WindowProbe.java` | the probe program, prints `PROBE ...` lines |
| `guest-boot.sh`, `guest.sh` | guest side: start `wayd`, then the probe |
| `watch.sh`, `judge.py` | screenshot and synthetic input; verdict |
| `expected-red.txt` | gaps known today, one per line with the reason |

Nothing downloaded from Mojang is committed or published. The Java probes live in `tools/linuxapps`
(gate `linuxcompat`, plain OpenJDK on musl).
