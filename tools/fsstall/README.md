# tools/fsstall

Gate: the system stays responsive while large files are written and fsynced.
`run.sh` boots four cores on a throttled AHCI disk and runs
`kernel/user/fsstall.fi`, which times a heartbeat, a directory listing, an exec
and the writes themselves against fixed latency bounds.

- Run: `/root/jarvis/bin/heavy bash tools/fsstall/run.sh`
- Status: RED, also with the fair `L_FS` and the split writes (roadmap r445). Do
  not merge it into main before it passes.
- Why: one `write()` keeps `L_FS` for its whole write-back and journal commit
  (`wb_end`), and waiters spin with interrupts off, so even the heartbeat stalls.
- Guest flushes become host `fsync` here, so numbers depend on the host disk.
  `cache=unsafe` on the drive removes that part; the bounds still fail.
- Diagnosis: append `cat /proc/bench` to the kernel script; the `tickgap` lines
  name the syscall and the lock hold time behind every gap.
- Crash safety of the split writes is covered by `fsrobust` and `jfault`, not here.
