# tools/pointersize

Gate for the pointer size setting (`pointer.size` 1..4, stored as `pointersize=` in `/etc/mouse.conf`, read by
`kernel/drv/hid/ptrcfg.fi`, drawn by `kernel/gfx/cursor.fi` + `kernel/ui/wm/wmcursor.fi`).

- `run.sh [uiscale]` boots the desktop once per step and measures the pointer (run through `/root/jarvis/bin/heavy`).
- `check.py` compares the box with the expected side (24 px * uiscale * step, max 96) and the tip position across steps.
- The boot-time size/hotspot table is checked by `tools/ptrcfg/run.sh` (`ptrcfg: pointer ...` lines vs `ref.py`).
