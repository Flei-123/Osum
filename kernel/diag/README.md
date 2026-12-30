# kernel/diag

Boot diagnostics and crash handling (panic notes, hang watchdogs, hardware dumps).

`keyscrub.fi` (called by `klogsave` at the first save of a boot): blanks typed keys that older systems left in `/var/log`, `/var/crash`, `/var/jarvis`. Gate: `klogpersist` section 5.

Safe mode lives in three files:
- `safe.fi` boot state machine (CMOS phase/fails/crumb), good-boot mark, `/proc/safe` state.
- `safefilter.fi` command-line filter levels (gpu, full with remote way, full) and the escalation rule.
- `safecmos.fi` CMOS byte layout and phase numbers.

Gates: `tools/safe/run.sh` (filter, fallback chain, `/proc/safe`), `tools/safe/desktop.sh` (good-boot mark, watchdog).

Profiler: `ripprof.fi` (core 0 timer samples, `/proc/kprof`). A desktop loop section over 200 ms also goes to the serial line as `kprof: slow sub=N ms=… at_rip=… <symbol>`: N is the `kgwm.sub(N)` call in `ui/kgui/kgrun.fi` that ends the section, the address is the most sampled one of exactly that stretch. Gate: `uihang` run A.

Hang detector: `hang.fi` (heartbeat per CPU, hard-peer/hard-self/soft checks, report + ACPI reset), `hangcpu.fi` (per-CPU snapshot, `/var/crash/*-hang.txt` text: `held-by task=` is a task id, `waiting-for-lock` is per CPU), `devwait.fi` (drivers mark long polled device waits so they are not reported as a hang; `nvme.await` does it since r1464), `bindwatch.fi` (deadline of a driver bind, boot word `nmibind=<s>`, default 90, capped at three quarters of an armed TCO watchdog's time so the reset that names a cause comes first; a bind that does not return, or a failed display takeover, ends in report + reset; the profiling NMI counts as the heartbeat of a CPU that binds with interrupts off). Gates: `tools/nmi/run.sh`, `tools/nvmetimeout/run.sh`, `tools/bindrescue/run.sh`.
