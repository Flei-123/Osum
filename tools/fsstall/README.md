# tools/fsstall

Gate: the system stays responsive while large files are written and fsynced.
`run.sh` boots four cores on a throttled AHCI disk and runs
`kernel/user/fsstall.fi`, which times a heartbeat, a directory listing, an exec
and the writes themselves against fixed latency bounds.

- Run: `/root/jarvis/bin/heavy bash tools/fsstall/run.sh`
- Counter-proof: `KERNEL=<kernel built from a main without the fair L_FS>` turns it red.
- Covers: `kernel/sync/fslock.fi`, `kernel/sys/sysfd/sysfdsplit.fi`.
- Crash safety of the split writes is covered by `fsrobust` and `jfault`, not here.
