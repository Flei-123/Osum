# tools/wm

Host-side sources of the window server's pointer shapes.

- `cursor2.py` -- the outlines of the first twelve shapes (24 x 24 grid) and the shape list `FORMEN`; running it prints and
  validates every outline. `cursor_glyphs_extra.py` -- crosshair, grab, grabbing, help, none.
- The kernel reads the tables, not these files: after an edit run `python3 -I tools/cursor/gen_tables.py` (writes `lib/cursor.fi`).
- Callers: `tools/cursor/gen_tables.py`, `tools/cursor/check.py` (gate `cursor`). Other files here are older helpers (`monitor.py` drives QEMU).
