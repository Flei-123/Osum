# tools/safe

Safe-mode gates (run through `/root/jarvis/bin/heavy`).

- `run.sh` -- sections A (safe word), B (panic chain + loop guard), B2, C (GPU crumb), D (graded filter: gpu / full+remote / full). `SAFE_KERNEL=<k.mb>` skips the build (use an old kernel for the counter-proof).
- `desktop.sh` -- good-boot mark and hang watchdog on a real desktop.

Code under test: `kernel/diag/safe*.fi`, `/proc/safe` in `kernel/fs/procfs/pfsys.fi`.
