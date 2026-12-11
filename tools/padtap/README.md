# tools/padtap

Gate `padtap`: a right click on the bare desktop must open the context menu with the mouse AND with a touchpad.

- `run.sh` boots the real desktop (tools/design/eh6.sh) with the SAM driver on a fake Surface EC and counts `desktop: context open` lines.
- `ec_pad.py` is that EC: it plays contact sequences (`twotap`, `onetap`, `corner`) one after another, paced by the guest's `key: ^[` serial echo of the drehbuch's Escape presses (no wall-clock timeline: it drifted against the drehbuch on a loaded host, and a touch right after a key press is rejected as a palm) (reuses tools/sam/ec.py and ptp.py).
- Run A (Win11 defaults): mouse, two-finger tap and corner press open a menu, a one-finger tap does not. Run B (counter-proof, `tap2=false`): the two-finger tap opens nothing.
- `PADTAP_CASES=on` runs only A, `PADTAP_KEEP=<dir>` keeps the serial logs.
- Related: tools/deskctx (mouse only, pictures), tools/touchgest (gesture machine), tools/sam (the fake EC).
