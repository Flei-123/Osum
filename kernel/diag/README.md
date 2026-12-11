# kernel/diag

Boot diagnostics and crash handling (panic notes, hang watchdogs, hardware dumps).

Safe mode lives in three files:
- `safe.fi` boot state machine (CMOS phase/fails/crumb), good-boot mark, `/proc/safe` state.
- `safefilter.fi` command-line filter levels (gpu, full with remote way, full) and the escalation rule.
- `safecmos.fi` CMOS byte layout and phase numbers.

Gates: `tools/safe/run.sh` (filter, fallback chain, `/proc/safe`), `tools/safe/desktop.sh` (good-boot mark, watchdog).

Hang detector: `hang.fi` (heartbeat per CPU, hard-peer/hard-self/soft checks, report + ACPI reset), `hangcpu.fi` (per-CPU snapshot, `/var/crash/*-hang.txt` text: `held-by task=` is a task id, `waiting-for-lock` is per CPU), `devwait.fi` (drivers mark long polled device waits so they are not reported as a hang; `nvme.await` does it since r1464). Gates: `tools/nmi/run.sh`, `tools/nvmetimeout/run.sh`.
