# tools/padtap

Gate `padtap`: a right click on the bare desktop must open the context menu with the mouse AND with a touchpad.

- `run.sh` boots the real desktop (tools/design/eh6.sh) with the SAM driver on a fake Surface EC and counts `desktop: context open` lines.
- `ec_pad.py` is that EC: it plays contact sequences (`twotap`, `onetap`, `corner`) one after another, paced by the guest's `key: ^[` serial echo of the drehbuch's Escape presses (no wall-clock timeline: it drifted against the drehbuch on a loaded host, and a touch right after a key press is rejected as a palm) (reuses tools/sam/ec.py and ptp.py).
- Run A (Win11 defaults): mouse, two-finger tap and corner press open a menu, a one-finger tap does not. Run B (counter-proof, `tap2=false`, `drag=false`): the two-finger tap opens nothing.
- `PADTAP_CASES=on` runs only A, `PADTAP_KEEP=<dir>` keeps the serial logs.
- Related: tools/deskctx (mouse only, pictures), tools/touchgest (gesture machine), tools/sam (the fake EC).
- Tap-and-hold: after the menus the drehbuch parks the mouse on the newest window's title bar (`fahretitel -1` in tools/design/drive.py); `taphold` taps, lifts, touches again, holds and slides. Run A: the window is dragged (second `wm: abgelegt` further right, same width = not maximised). Run B (`drag=false`): at most the tap's release is logged, nothing is dragged (in practice 0: the tap did not reach the title bar in that run, cause open). Logic gate for the same rule without QEMU desktop timing: tools/titledbl.
