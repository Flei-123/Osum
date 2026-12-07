# tools/rowscroll

Host gate for `lib/fui/rowscroll.fi`, the pixel scroll model that table (ct) rows run on (r1302 part 2).

- `host.fi`: offset between two rows (not a multiple of the row height), draw positions vs hit test, set-top snap, rubber band at both ends, immediate spring release after `SCROLL_END`.
- `run.sh`: builds and runs the test, mutates the lib (8 mutants, each must turn the test red) and greps the wiring in `kernel/user/fuiscene/{fsrun,fsdraw}.fi` (scroll, scroll end, tick, clip, hit test).
- Run: `bash tools/rowscroll/run.sh` (host only, seconds).
- Users: `kernel/user/fuiscene/fsctpix.fi` (one viewport per table slot). Related gates: `overscroll`, `settingstp`, `explorer3`.
