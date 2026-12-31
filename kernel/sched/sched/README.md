# kernel/sched/sched

Scheduler bodies. `kernel/sched/sched.fi` keeps the export block, the file header and one-line wrappers; bodies live here.

- `schedbase`: shared statics.
- `schedcpu`: CPU masks, affinity, groups, current task.
- `schedtask`: task creation, stacks, guard pages, signal clearing.
- `schedacct`: budgets, FPU state, counters, task entry.
- `schedrun`: tick, schedule, run-queue and kick helpers.
- `schedtick`: who a timer tick is charged to (task, processor and cycle counters).
- `schedpoll`: idle wait, input notes, poll sleep/kick, ptrace parking.
- `schedexit`: exit, zombies, groups, kill. `become_zombie` is the only way into `S_ZOMBIE`: it wakes waiters and reports a dead process (hook `process_dead` -> `signal.child_dead`, SIGCHLD).
- `scheddump`: task dump.

Gates: `posix`, `handle`, `unterbau`, `multicore`, `netdidle` (no tick gets lost).
