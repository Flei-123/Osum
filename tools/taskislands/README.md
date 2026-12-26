# tools/taskislands

Gates for the floating task bar (window panes, `kernel/ui/wm/wmpanes.fi`, `kernel/user/taskbar/tbisland.fi`).

- `run.sh` (gate `taskislands`, two boots): islands, gap, colour of the design, clicks, calendar. `check.py` judges the
  screenshot over a striped wallpaper and the serial log. Counter-proofs: a tree without window panes must fail the gap
  check, a grey island tint must fail the colour check.
- `fullscreen.sh` (gate `taskfull`, three boots): a window made fullscreen with F11 and the fullscreen video player cover
  both islands; click, Windows key, way back. `fullscreen.py` judges. Counter-proof: no fullscreen layer.
- `lib.sh` is shared by both. Run with `/root/jarvis/bin/heavy bash tools/taskislands/<script>`; KVM.
