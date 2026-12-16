# tools/padscroll

Gate `padscroll`: a two-finger scroll on a synthetic Surface touchpad reaches the pointer layer as scroll steps.

- `run.sh` boots the desktop with the SAM driver on the fake EC of `tools/padtap/ec_pad.py` (scenario `twoscroll`) and counts the hid trace lines `hidev: scroll dx=.. dy=..` (trace on through the boot words `inputdiag usbpoll`).
- Run A: `/etc/touchpad.conf` scroll=true, scroll steps must appear. Run B (counter-proof): scroll=false, none may appear — the state the Surface was in when the Boss reported "two-finger scroll broken" (13.12.).
- Window delivery is the same for every app (wm `scroll_out` -> `E_SCROLL_Y/X`); app-side scrolling is covered by `hostscroll`, `overscroll`, `rowscroll`.
- Both runs also check the `pad gest=.. scroll=.. speed=.. on=.. gscrl=.. steps=.. fingers=..` line of /proc/inputdiag (kernel/fs/procinput.fi).
- `PADSCROLL_KEEP=<dir>` keeps the serial logs. Related: tools/padtap, tools/touchgest, tools/sam.
