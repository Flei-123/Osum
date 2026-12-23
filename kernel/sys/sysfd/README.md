# kernel/sys/sysfd

File-descriptor syscalls (open, close, dup, read/write, sockets-as-fds, fsync, event fds). `kernel/sys/sysfd.fi` keeps the
export block and one-line wrappers; the bodies live here.

- `sysfdbase`: shared statics.
- `sysfdnode`: device/dir/attribute checks and `/dev` opens.
- `sysfdclose`: close, dup, lseek, FIFO/shm opens, cached serving.
- `sysfdsync`: fsync and staged writes, socket address helpers.
- `sysfdstream`: pipe/stream/unix-socket byte movement, wireless recv/send.
- `sysfdctx`: context bits, ftruncate, pipe creation, unix-socket read/write scopes.
- `sysfdev`: event/netlink/recvfrom reads.
- `sysfdwrite`: write paths (checked, stream, steps) and sendto.
- `sysfdsplit`: when a large write may give up the file system lock between two chunks.
- `sysfdopen`: `do_open`, named/VFS opens, fanotify reads.
- `sysfdio`: positional/vector read and write.

Callers: the syscall table in `kernel/sys/sys.fi` and friends via the wrappers. Gates: `posix`, `handle`, `unterbau`, `fdrace`, `readvfile`, `fsstall`.
