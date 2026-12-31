# kernel/fs/procfs

Generators for the `/proc` files (one `make_*` / `make` per file, registered in `pfreg.fi`). Helpers `w_*` for writing text live in `pfproc.fi`.

- `pfcpustat.fi`: per-CPU tick rows behind `/proc/stat`; the aggregate `cpu` line is the sum of the rows.
- `pfinterrupts.fi`: `/proc/interrupts` (`LOC:`, `TLB:`, `FIN:`; counters from `arch/x86_64/irqstat.fi`).
- `pfpower.fi`: idle-entry counters and package C-state / RAPL MSRs in `/proc/cpus` (MSR list: `pwr/idlecpu.fi`).
- `exe`, `cwd`, `root` under `/proc/<pid>` are links (`pfnode.fi`); opening them is resolved in `kernel/sys/sysfdalias.fi`, not by the path walk. Test: `ONLY=t_procroot`.

Tests: `ONLY=t_procextra bash tools/unterbau/run.sh` (stat, interrupts), `tools/pcipm/run.sh` (interrupts columns).

`/proc/gpu` field meanings and units: `docs/PROC-GPU.md`.
