# tools/appsandbox

Bypass matrix of the app file sandbox (docs/APP-RECHTE-ENERGIE.md section 9).

- `run.sh` -- QEMU gate: one `apprights tryfs <mode> <app> <path> [path2]` call per row of `cases.txt`, compares the verdict
  (`OK`, `DENY`, `ERR<n>`, `EXECRAN`) with the expected one, then four counter-probe kernels (confinement, link refusal,
  per-pid /proc rule, exec check disabled). `MEASURE=1` prints gaps instead of failing. `CASES=<file>` runs another table.
- `cases.txt` -- `mode|app|path|path2|expected|why`; order matters (rows share one disk).
- Guest side: `kernel/user/apptryfs.fi` (modes), `kernel/user/applabel.fi` (sticky label), `kernel/user/apprights.fi` (CLI).
- Kernel side: `kernel/ipc/appfs.fi`, `lib/apprights/fspolicy.fi`.
- Run only through `/root/jarvis/bin/heavy`, never two gates at once in one tree (the counter-probes edit lib/kernel files).
