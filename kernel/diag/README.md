# kernel/diag

Boot diagnostics and crash handling (panic notes, hang watchdogs, hardware dumps).

Safe mode lives in three files:
- `safe.fi` boot state machine (CMOS phase/fails/crumb), good-boot mark, `/proc/safe` state.
- `safefilter.fi` command-line filter levels (gpu, full with remote way, full) and the escalation rule.
- `safecmos.fi` CMOS byte layout and phase numbers.

Gates: `tools/safe/run.sh` (filter, fallback chain, `/proc/safe`), `tools/safe/desktop.sh` (good-boot mark, watchdog).
