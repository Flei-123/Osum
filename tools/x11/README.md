# tools/x11

X11 apps through Xwayland + `xwayland-satellite` (an ordinary Wayland client of `wayd`; we write no X window manager).
The guest side is `kernel/user/wayd/wd_x11.fi` (start on demand) and `kernel/user/x11env.fi` (DISPLAY for every
Linux app). Store package: `runtime-x11`, on top of `runtime-glibc-debian13`.

Gate: `/root/jarvis/bin/heavy bash tools/x11/run.sh [<workdir>]` (needs docker and network).

| file | job |
|---|---|
| `x11.tsv`, `x11.lock` | pinned Debian packages of `runtime-x11` (`lxstore/debset.py lock x11.tsv`) |
| `satellite.lock` | pinned upstream release of xwayland-satellite (Debian has no package) |
| `build.sh`, `build-in-container.sh` | build it and the probes in a Debian 13 container, cached |
| `mkx11.py` | builds the `runtime-x11` store package |
| `run.sh`, `tree.py`, `drive.py`, `guest/` | the gate: guest image, real input, verdict |
| `probe/clipprobe.c` | one source for the GTK 2 (X11) and GTK 3 (Wayland) end of the clipboard |
| `test.tsv`, `test.lock` | xterm, only for the gate |

Limits: Xwayland renders in software (`-glamor none`). A `.deb` pulls `runtime-x11` only when it depends on a
library of `x11.lock`.
