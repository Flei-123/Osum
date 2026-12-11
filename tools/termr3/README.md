# tools/termr3 -- ring 3 terminal gates

- `run.sh` (+ `script.txt`, `check.py`): echo, exit, tabs. Gate `termr3`.
- `features.sh` (+ `features.txt`, `features.py`): scrollback wheel, mouse selection, Ctrl+Shift+C/V,
  tab close hangs up its job. Gate `termr3-features`.
- `keys.sh` (+ `keys.txt`, `keys.py`): a held key repeats (letter and Left arrow), Ctrl+C copies a
  selection, Ctrl+V pastes. Gate `termr3-keys`. Uses the `taste_halten <key> <ms>` driver command.
- `zoom.sh` (+ `zoom.txt`, `zoomold.txt`, `zoom.py`): Ctrl+Plus/Minus/0 and Ctrl+wheel change columns, rows and the glyph
  height in the picture, Ctrl+0 returns, the "120 %" overlay shows and goes, the tabs sit in the title bar (plus button in the
  caption-button row). Counter-proof run: kernel word `nostrip` (strip stays a row under the title bar) and the same keys WITHOUT
  Ctrl (nothing zooms). Gate `termr3-zoom`. `ZOOM_KEEP=<dir>` keeps serial + pictures, `ZOOM_SKIP_OLD=1` skips the counter-proof,
  `ZOOM_SHOTS=1` refreshes `docs/shots/termr3/z*.png`. Drive command `strg_rad <n>` (tools/design/drive.py) = Ctrl held + wheel.

Code under test: `kernel/user/terminal/`, key repeat in `kernel/drv/hid/kbdrepeat*.fi`, zoom keys in `kernel/drv/hid/kbd.fi`,
Ctrl+wheel in `kernel/ui/wm/wmzoom.fi`.
