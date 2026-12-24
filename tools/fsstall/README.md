# tools/fsstall

Gate: the system stays responsive while large files are written and synced.
`run.sh` boots four cores on a throttled AHCI disk (4 MB/s, 200 IOPS) and runs
`kernel/user/fsstall.fi`: three writers (one flushes with `sync`, two with
`fsync`) keep the file system busy while a heartbeat, a directory listing and
an exec are timed against latency bounds and have to come round often enough.

The same load is then killed hard `CRASHES` times with a fourth process that
flushes small files (`keep`): the remounted image has to be structurally sound
(`tools/fsrobust/check.py`) and every file reported as flushed has to be there
with its content (`durable.py`).

- Run: `/root/jarvis/bin/heavy bash tools/fsstall/run.sh`
- Knobs: `KERNEL=<k.mb>` measures an already built kernel; `CRASHES`, `CACHE`,
  `SECS`, `WRITERS`, `IOPS`, `BPS`, `LIMIT_*_MS`, `MIN_*_OPS`, `KEEP_LOG`.
- `smpfrueh` is required: without it the boot script runs before the other cores
  start, and everything is measured on one core.
- `CACHE=unsafe` is the default: with `writeback` every guest flush is a host
  `fsync`, and the numbers measure the host disk.
- The crash runs use `cache=directsync`, otherwise the host page cache would
  survive the kill.
- What it protects: the long writers queue on `kernel/sync/bulklock.fi` instead
  of spinning on the fs lock, and old dirty data is written back in slices
  before a large write. Counter-proofs: a kernel without them fails the `ls` and
  `exec` checks (`KERNEL=` with a build of the old main); a kernel whose `fsync`
  and `sync` do nothing loses reported files.
- Latencies depend on host load: repeat a red run before reading much into it.
- Diagnosis: `cat /proc/bench` in the kernel script (`tickgap` lines name the
  syscall behind every gap), `cat /proc/vfscache` for `fslock.*` hold times.
