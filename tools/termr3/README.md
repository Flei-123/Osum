# tools/termr3 -- ring 3 terminal gates

- `run.sh` (+ `script.txt`, `check.py`): echo, exit, tabs. Gate `termr3`.
- `features.sh` (+ `features.txt`, `features.py`): scrollback wheel, mouse selection, Ctrl+Shift+C/V,
  tab close hangs up its job. Gate `termr3-features`.
- `keys.sh` (+ `keys.txt`, `keys.py`): a held key repeats (letter and Left arrow), Ctrl+C copies a
  selection, Ctrl+V pastes. Gate `termr3-keys`. Uses the `taste_halten <key> <ms>` driver command.

Code under test: `kernel/user/terminal/`, key repeat in `kernel/drv/hid/kbdrepeat*.fi`.
