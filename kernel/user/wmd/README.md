# kernel/user/wmd

Window-manager observer/presenter program `wmd`, split out of `kernel/user/wmd.fi` (pure move). `wmd.fi` keeps only
the `u_start` entry that dispatches to `run_observe` or `run_present`.

- `wmd_base.fi`: shared constants and statics.
- `wmd_chrome.fi`: pixel helpers, shadows, window chrome (caption, tabs, icons, buttons) and screen readback.
- `wmd_run.fi`: argument parsing, `run_observe` and `run_present`.

Callers: started from `kernel/user/bootcfg.fi` and gate scripts (`winfloat`, `winfloatlock`, `gpucompdesk`, `elevate`).
Gates: `winfloat`, `winfloatlock`, `gpucompdesk`.
