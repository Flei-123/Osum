# kernel/sys/compat32

System calls for 32-bit x86 user code.

- `int80.fi`: the `int $0x80` gate and its i386 number table. Unknown numbers return ENOSYS and are logged once.
  Seccomp-filtered processes get ENOSYS (filters are only evaluated for the x86-64 ABI).
- `threadarea.fi`: set_thread_area / get_thread_area (GDT TLS slots).
- `modifyldt.fi`: modify_ldt (also 64-bit number 154) and the LDT pool slots.

Callers: `arch/x86_64/trap.fi` (vector 0x80), `sys/syscompat.fi` (154), `sys/sysproc/sysprocfork.fi` (`fork_copy`). The task life cycle hooks of
`segstate.fi` are in `sched/sched/schedacct.fi` (switch), `sched/sched/schedtask.fi` (slot reuse),
`sys/sysproc` (fork, clone, exec, arch_prctl) and `sched/signal.fi` (CS/SS around handlers).
The hardware side is in `arch/x86_64`: `selectors.fi`, `userdesc.fi` (the only place user input becomes a
descriptor), `ldt.fi`, `segstate.fi`, `compat.s`.

Gate: `bash tools/compat32/run.sh`.

Limits: 8 processes with an LDT at once. Not here yet: ELF32 loading, the other i386 calls, i386
signal frames, ptrace syscall stops for `int $0x80` and real CS in ptrace registers, selectors and
TLS across hibernation.
