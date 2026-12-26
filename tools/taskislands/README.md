# tools/taskislands

Gate for the floating task bar (window panes, `kernel/ui/wm/wmpanes.fi`, `kernel/user/taskbar/tbisland.fi`).

- Run: `/root/jarvis/bin/heavy bash tools/taskislands/run.sh` (two boots, KVM).
- `check.py` judges the screenshot over a striped wallpaper and the serial log.
- Counter-proof: a kernel without window panes must fail the gap check.
