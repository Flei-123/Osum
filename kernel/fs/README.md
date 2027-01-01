# kernel/fs

File systems, the VFS and the objects behind file descriptors.

Descriptor objects with their own module
- `file.fi`: the open file table and the descriptor tables (limit per process: `sched/rlimit.fi`), `fdspace.fi` grows them.
- `pipes.fi`: pipes and FIFOs; callers are `sys/` (read/write, poll, fcntl) and `file.fi` (close).
- `evfd.fi`: eventfd, timerfd, epoll, inotify; `unixsock.fi`: AF_UNIX sockets and shared memory.

File systems
- VFS (`vfs`, `mnt`, `vfsops`), the native one (`fs`, `fs/`, `ofs*`, journal in `ofsj*`), foreign ones (`ext4*`, `fat*`, `exfat*`, `ntfs*`) and the proc/dev files.
- NTFS is read only: `ntfs.fi` is what the VFS sees, the driver lives in `ntfs/`, `volio.fi` is the block layer below it (window cache, BitLocker decryption, write guard). Gate `tools/windrive`.
- One global lock (`sync/fslock`, spinning) guards them. Long writers (large write, fsync, sync) queue on the sleeping `sync/bulklock` first.
- Write-back: `wbscope` wraps a write in a scope, `wbdrain` writes dirty blocks back in slices, `jsync` serves fsync, `wbtask` is the task that writes changes back on its own, `syncall` serves sync and reboot.
- Journal order: `docs/OFS-JOURNAL.md`.

Shared file mappings
- One page object per mapped file (`docs/MMAP-SHARED.md`): `mapview` keeps file I/O coherent with it, `mapfile` moves pages between object and file, `mapfault` serves missing pages (SIGBUS beyond the end), `mapcut` takes pages away when a file shrinks (callers: `sys/filemap`, fault hook, fsync, sync). Gate `tools/mapcoherent`.

Unlinked but held files
- `fs/orphan_release` (`fs/fscorphan.fi`) keeps the blocks of a file that a descriptor or mapping still holds; `inodepin.fi` lists them, `inodeholders.fi` answers who holds. Test: `ONLY=t_unlinked`.

Tests: `tools/unterbau` (`t_linuxsurface`, `t_linuxdeep`), `tools/posix`; file systems: `tools/fsstall` (latency under write load), `fsrobust`, `jfault`, `groupcommit`, `wblazy`.
`fsgrow` extends a file system over a grown partition once, `fsregrow` every further time (gate `tools/rootmove`).
