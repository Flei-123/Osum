# tools/popups

Gate for menus, long lists and tooltips that leave their program window (`kernel/user/fuiscene/{fspopout,uipopmenu,
fstipout}.fi`, `kernel/ui/wm/wmtransient.fi`): focus stays with the program, keys reach the list, scale 1 and 2. A third run signs in (uid 1000) and checks that
popups are never program windows (`kernel/ui/wm/wmpopup.fi`): no button in the task bar, not in Alt+Tab, and that a session
program's menu and tooltip still rise (`wmtransient.fi`). The same run opens a second window of the demo: its menu and tooltip have to rise and take keys like the first
window's, although the program reuses one popup window. The session run ends with an attacker (`kernel/user/popupattack.fi`, in place of `/bin/calc`): popups raised by right and a desktop-layer window nobody pressed must not
come back above another program, whether they were hidden, raised while hidden or clicked.
Wayland popups: `tools/wayland/popup.sh`; the drag picture:
`tools/wayland/dragbar.sh`.

- `run.sh [outdir]` — builds the image once per scale via `tools/design/audit.sh` (QEMU/KVM, run through `bin/heavy`).
- `session.txt` / `check_session.py` — the signed-in run.
- `script.txt` — driving steps, all by element name (`tools/design/popupnames.py`).
- `check.py` — judges serial lines and screenshots.
- `kernel/user/popupdemo.fi` — the test program (40-row list, short menu, edge tooltip).
