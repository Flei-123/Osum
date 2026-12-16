# tools/cursor

Gate `cursor`: the mouse pointer shapes of the compositor.

- `run.sh` boots the desktop in QEMU, moves the pointer over the places of a window (`script.txt`) and checks the
  picture around the hot spot against the shapes of `lib/cursor.fi` (`check.py`); counter-proof with the kernel word `noshapes`.
- `cssmap_check.py` (host only) checks `kernel/user/uikit/uishape.fi`: the table that turns a CSS `cursor` keyword
  (wire order of Certus) into a pointer form, and that its form numbers equal the `F_*` numbers of `lib/cursor.fi`.
- Callers of the table: the Certus backend (`lib/window/osum.fi` in the Certus tree, `r_cursor`).
