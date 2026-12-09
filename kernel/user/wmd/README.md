# kernel/user/wmd

Window-manager observer/presenter program `wmd`, split out of `kernel/user/wmd.fi` (pure move). `wmd.fi` keeps only
the `u_start` entry that dispatches to `run_observe` or `run_present`.

- `wmd_base.fi`: shared constants and statics.
- `wmd_chrome.fi`: pixel helpers, shadows, window chrome (caption, tabs, icons, buttons) and screen readback.
- `wmd_pointer.fi`: the mouse arrow (S6d). Reads table header words 10 / 11 (`wmcursor.table_word` / `table_pos`), rasterises with `lib/cursor.fi`, blends over composed pixels only.
- `wmd_run.fi`: argument parsing, `run_observe` and `run_present`.

Callers: gate scripts only (`tools/comp/{shadow,present,chrome,pointer}.sh`, `tools/themestore/run.sh`, `tools/elevate/run.sh`, `tools/gpucomp/desktop.sh`).
Gates: `comp`, `shared`, `chrome`, `winfloat`.
