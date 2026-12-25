# kernel/fs

File systems, the VFS and the objects behind file descriptors.

Descriptor objects with their own module
- `file.fi`: the open file table and the descriptor tables (limit per process: `sched/rlimit.fi`), `fdspace.fi` grows them.
- `pipes.fi`: pipes and FIFOs; callers are `sys/` (read/write, poll, fcntl) and `file.fi` (close).
- `evfd.fi`: eventfd, timerfd, epoll, inotify; `unixsock.fi`: AF_UNIX sockets and shared memory.

File systems
- VFS (`vfs`, `mnt`, `vfsops`), the native one (`fs`, `fs/`, `ofs*`, journal in `ofsj*`), foreign ones (`ext4*`, `fat*`, `exfat*`, `ntfs*`) and the proc/dev files.
- One global lock (`sync/fslock`, spinning) guards them. Long writers (large write, fsync, sync) queue on the sleeping `sync/bulklock` first.
- Write-back: `wbscope` wraps a write in a scope, `wbdrain` writes dirty blocks back in slices, `jsync` serves fsync, `wbtask` is the task that writes changes back on its own, `syncall` serves sync and reboot.
- Journal order: `docs/OFS-JOURNAL.md`.

Tests: `tools/unterbau` (`t_linuxsurface`, `t_linuxdeep`), `tools/posix`; file systems: `tools/fsstall` (latency under write load), `fsrobust`, `jfault`, `groupcommit`, `wblazy`.
