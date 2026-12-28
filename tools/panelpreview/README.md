# tools/panelpreview

Pictures of the quick settings panel (`kernel/user/qs.fi`, `qspanel/`) in seconds, without booting QEMU.

    bash tools/panelpreview/run.sh [mode=light|dark] [lang=en|de] [scale=1|1.5|2] [nets=20e] [out=<dir>] [page[:key]...]

- `run.sh` builds `kernel/user/paneldemo.fi`, runs it on the host with `osumrun` of `tools/settingspreview` (made-up hardware and
  networks) and writes `panel-<page>.png` + `.log`. `page:key` presses a control first, `1:60` opens the first network.
- `compose.py` puts the translucent panel on the wallpaper; the blur is only an estimate, the real one is the window server's.
- `check.sh` gate `panelpreview`: every page renders dark and light, sizes, complete style sheet, no hand-painted control.
