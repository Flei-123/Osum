# tools/rowscroll

Host gate for the pixel scroll models of row lists (r1302 parts 2+3): `lib/fui/rowscroll.fi` (uniform rows, table ct slots) and `lib/fui/unitwin.fi` (variable-height units in a pane).

- `host.fi`: offset between two rows (not a multiple of the row height), draw positions vs hit test, set-top snap, rubber band at both ends, immediate spring release after `SCROLL_END`.
- `run.sh`: builds and runs the test, mutates the lib (8 mutants, each must turn the test red) and greps the wiring in `kernel/user/fuiscene/{fsrun,fsdraw}.fi` (scroll, scroll end, tick, clip, hit test).
- `unitwin_host.fi`: window over variable-height units (first/end unit at a pixel offset, spacers add up to the content height); run.sh mutates `unitwin.fi` too (5 mutants).
- Wiring greps also cover the Wi-Fi list (`qsnet.fi`, `qsnetplan.fi`) and the virtual list (`rowlist.fi`, `scenedemo.fi`), which scroll in a fuiscene pane instead of keeping a row index.
- Run: `bash tools/rowscroll/run.sh` (host only, seconds).
- Users: `kernel/user/fuiscene/fsctpix.fi` (one viewport per table slot), panes via `fuiscene.pane_open` in `qsnet.fi` and `rowlist.fi`. Related gates: `overscroll`, `settingstp`, `explorer3`.
