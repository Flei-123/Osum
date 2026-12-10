# tools/radscale

Gate: corner radii stay in points at interface scale 1/2/3 (WinUI: controls 4 pt, overlays 8 pt).

- `run.sh` boots the task manager (its navigation table always has a selected row) three times (`tools/alltag/build.sh`, `uitrace=yes`), then a
  counter-proof copy where `kernel/user/fuib.fi` copies the scaled `uitheme.metric()` radii into
  fUi (the old "every row is a pill" bug at scale 3); that run must fail.
- `check.py` reads the `fuiscene: table-sel` trace (`kernel/user/fuiscene/fsradtrace.fi`) and the
  screenshot: theme `r_*` in points, the selected row radius in pixels, and its corner pixels.
- Run through heavy: `/root/jarvis/bin/heavy bash tools/radscale/run.sh`. Registered in `tools/qa/gates.tsv`.
