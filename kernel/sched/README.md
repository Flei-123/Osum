# kernel/sched

Tasks and time: the scheduler, signals, futexes, clocks and the timers of the process API.

Entry points
- `sched.fi` is the facade over `sched/` (run queues, sleep, wake) and `proc/` (address spaces).
- `hrt.fi` programs the per-CPU timer between the 10 ms ticks: fine sleeps and the earliest kernel timer deadline.
- `ktimer.fi` fires timerfd (`fs/evfd.fi`), POSIX timers (`ptimer.fi`) and alarm/setitimer (`signal.fi`); called from the timer
  interrupt in `arch/x86_64/trap.fi`. All of them count monotonic nanoseconds.
- `fsshare.fi` is the CLONE_FS share group (cwd, root, umask); `ipc/uio.fi` publishes changes to it.
- `sched/schedtask.fi` creates tasks; only user tasks get a parent, kernel tasks are never waitable.
- The tick clock (`arch/x86_64/trap.fi: count_ticks`) follows the TSC, so fine-timer interrupts do not speed up sleeps.

Tests: `tools/unterbau` (`t_linuxdeep`: clone flags, shared fs context, timers; `t_threads`, `t_proc`), `tools/tscspan`,
`tools/limits`.
