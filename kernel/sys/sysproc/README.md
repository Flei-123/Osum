# kernel/sys/sysproc

Process syscalls. `kernel/sys/sysproc.fi` keeps the export block and one-line wrappers; bodies live here.

- `sysprocbase`: shared statics.
- `sysprocclock`: comm name, clock/time calls, nanosleep, adjtimex, arch calls.
- `sysprocfork`: fork/clone/vfork, siginfo, time-of-day, random.
- `sysprocexec`: execve, wait4 and zombie lookup.
- `sysprocspawn`: exec/spawn, setenv, priorities, waitid, pstat counts.
- `sysprocid`: ids, groups, pstat, reboot.
- `sysprocres`: affinity, cpu, rusage, rlimit, sysinfo.

Gates: `posix`, `handle`, `unterbau`.
