# kernel/user/wmd

Window-manager observer/presenter program `wmd`, split out of `kernel/user/wmd.fi` (pure move). `wmd.fi` keeps only
the `u_start` entry that dispatches to `run_observe` or `run_present`.

- `wmd_base.fi`: shared constants and statics (buffers, table snapshots, the counters of a cycle).
- `wmd_chbase.fi`: constants and statics shared by the chrome modules (the former `wmd_chrome.fi`, split in r1336).
- `wmd_screen.fi`: screen readback, mask helpers, table snapshots and the shadow compositor.
- `wmd_chmix.fi`: chrome pixel primitives (fill, mix, round shapes) and the chrome page snapshot.
- `wmd_chcap.fi`: caption bar, title text, symbols and icons.
- `wmd_chwin.fi`: whole-window chrome (`ch_window`, tabs, strip) and the `chrome-geo` line.
- `wmd_pointer.fi`: the mouse arrow (S6d). Reads table header words 10 / 11 (`wmcursor.table_word` / `table_pos`), rasterises with `lib/cursor.fi`, blends over composed pixels only.
- `wmd_blur.fi`: blur and glass windows (S6c). Reads table header words 12 / 13 and row word 11 bits 34 / 35 / 40..47 (`kernel/ui/wm/wmblurpub.fi`), saves the backdrop mask before the window clears its rectangle, composes only pixels whose whole backdrop was judged. Options `noblur=1` / `noglass=1` are the counter-proofs.
- `wmd_blurmath.fi`: the pure pixel maths of `wmblur` / `wmglass` (clamped box blur with the kernel's rounding, grain, rim, glass tint, plate mix).
- `wmd_args.fi`: `has_prefix`, `arg_num`.
- `wmd_cycle.fi`: one cycle of the observer: window table snapshot, composing every window, then the judge.
- `wmd_judge.fi`: compares the composed picture with the screen and fills the counters.
- `wmd_run.fi`: `run_observe` (the cycle loop and the cycle line).
- `wmd_present.fi`: `run_present`, the presenting compositor.
- `wmd_dump.fi`: `dumpshown=N` writes the input of a settled cycle with N windows on screen, and the kernel screen, to the console (tools/gpudesk/replay.sh).

The chrome painters (`wmd_ch*.fi`) draw on `wmd_base.canvas`; `tools/gpudesk/decor.fi` uses them too.

Callers: `tools/gpudesk`, and gate scripts (`tools/comp/{shadow,present,chrome,pointer,glass}.sh`, `tools/themestore/run.sh`, `tools/elevate/run.sh`, `tools/gpucomp/desktop.sh`).
Gates: `comp`, `shared`, `chrome`, `winfloat`; `tools/comp/glass.sh` (S6c).
