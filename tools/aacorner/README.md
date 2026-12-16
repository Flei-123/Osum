# tools/aacorner

Pixel gate for the corners of frameless popup windows: tooltip, toast, OSD (`barpop.fi`),
context menu (`fuiscene/uipopmenu.fi`) and the control panel (Win+A, `qs.fi`).

- `run.sh` — builds once, boots four QEMU runs via `heavy` (scale 1 dark, scale 2 light,
  strong transparency, mutant with the old full-window card/panel plates) and measures every surface.
- `aacorner.py <ppm> x y w h radius [corners] [--harden] [--ground <ppm>]` — compares the corner
  squares with an ideal anti-aliased arc; `bad` = pixels off by more than 12 levels (double arc,
  dark fringe), `soft` = arc pixels with coverage alpha.
- `scene.txt` — the click script (tooltip, toast, menu, start menu, Win+A, OSD series).

Gate: `aacorner` in `tools/qa/gates.tsv`; run with `bash tools/aacorner/run.sh` (each VM run is its own `heavy` job).
