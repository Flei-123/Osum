# tools/popups

Gate for menus, long lists and tooltips that leave their program window (`kernel/user/fuiscene/{fspopout,uipopmenu,
fstipout}.fi`, `kernel/ui/wm/wmtransient.fi`): focus stays with the program, keys reach the list, scale 1 and 2.

- `run.sh [outdir]` — builds the image once per scale via `tools/design/audit.sh` (QEMU/KVM, run through `bin/heavy`).
- `script.txt` — driving steps, all by element name (`tools/design/popupnames.py`).
- `check.py` — judges serial lines and screenshots.
- `kernel/user/popupdemo.fi` — the test program (40-row list, short menu, edge tooltip).
