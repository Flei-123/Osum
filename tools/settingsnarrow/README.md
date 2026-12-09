# tools/settingsnarrow

Gate `settingsnarrow` (QEMU): Settings in narrow / low windows — navigation mode (list -> page -> Back), scrolling lists and pages.

- `run.sh [<outdir>] [cfg ...]` — entry point (start through `/root/jarvis/bin/heavy`); cfgs `nav1`, `nav2` (scale 2), `low`.
- `check.py <cfg> <serial> <dir>` — reads `settings: layout nav= detail= scroll= content= view= off= last=` lines and the pictures.

Scroll-to-the-end check: when `off == content - view`, the deepest control (`last=`, from `fuiscene.pane_reach`) must end inside the window.
The page wheel to the end runs with the pointer in the middle of the page (over an inner table on the nav pages), so it also covers
wheel chaining from an inner table to the page (`fsrun.takes_wheel`).
