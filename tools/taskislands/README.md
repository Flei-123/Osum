# tools/taskislands

Gates for the floating task bar (window panes, `kernel/ui/wm/wmpanes.fi`, `kernel/user/taskbar/tbisland.fi`).

- `run.sh` (gate `taskislands`, two boots): islands, gap, colour of the design, clicks, calendar. `check.py` judges the
  screenshot over a striped wallpaper and the serial log. Counter-proofs: a tree without window panes must fail the gap
  check, a grey island tint must fail the colour check.
- `fullscreen.sh` (gate `taskfull`, three boots): a window made fullscreen with F11 and the fullscreen video player cover
  both islands; click, Windows key, way back. `fullscreen.py` judges. Counter-proof: no fullscreen layer.
- `maximized.sh` (gate `taskmax`, eleven boots): the conf key `maximized`: dock (default when missing), hide with reveal
  at the edge, float read at boot, closing the window, live switch in Settings (`maximized.py` judges), and the docked cells
  left aligned at 100, 150 and 200 % and on a side edge (`cells.py`: equal symbols, first cell at pixel 0, clicks in
  both corners). Counter-proofs: a taskbar that keeps the floating reserve under maximised windows, and one that
  keeps the floating inset.
- `lib.sh` is shared by `run.sh` and the others. Run with `/root/jarvis/bin/heavy bash tools/taskislands/<script>`; KVM.
