# kernel/user/wmd

Window-manager observer/presenter program `wmd`, split out of `kernel/user/wmd.fi` (pure move). `wmd.fi` keeps only
the `u_start` entry that dispatches to `run_observe` or `run_present`.

- `wmd_base.fi`: shared constants and statics.
- `wmd_chbase.fi`: constants and statics shared by the chrome modules (the former `wmd_chrome.fi`, split in r1336).
- `wmd_screen.fi`: screen readback, mask helpers, table snapshots and the shadow compositor.
- `wmd_chmix.fi`: chrome pixel primitives (fill, mix, round shapes) and the chrome page snapshot.
- `wmd_chcap.fi`: caption bar, title text, symbols and icons.
- `wmd_chwin.fi`: whole-window chrome (`ch_window`, tabs, strip) and the `chrome-geo` line.
- `wmd_pointer.fi`: the mouse arrow (S6d). Reads table header words 10 / 11 (`wmcursor.table_word` / `table_pos`), rasterises with `lib/cursor.fi`, blends over composed pixels only.
- `wmd_run.fi`: argument parsing, `run_observe` and `run_present`.

Callers: gate scripts only (`tools/comp/{shadow,present,chrome,pointer}.sh`, `tools/themestore/run.sh`, `tools/elevate/run.sh`, `tools/gpucomp/desktop.sh`).
Gates: `comp`, `shared`, `chrome`, `winfloat`.
