# tools/radscale

Gate: corner radii stay in points at interface scale 1/2/3 (WinUI: controls 4 pt, overlays 8 pt).

- `run.sh` boots the task manager (its navigation table always has a selected row) three times (`tools/alltag/build.sh`, `uitrace=yes`), then a
  counter-proof copy where `kernel/user/fuib.fi` copies the scaled `uitheme.metric()` radii into
  fUi (the old "every row is a pill" bug at scale 3); that run must fail.
- `check.py` reads the `fuiscene: table-sel` trace (`kernel/user/fuiscene/fsradtrace.fi`): theme
  `r_*` in points and the selected row radius in pixels. No corner-pixel check: under TCG the
  screenshot at scale 2/3 still showed the empty window after the trace (not reliable yet).
- Run through heavy: `/root/jarvis/bin/heavy bash tools/radscale/run.sh`. Registered in `tools/qa/gates.tsv`.
