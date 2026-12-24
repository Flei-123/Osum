# kernel/fs

File systems, the VFS and the objects behind file descriptors.

Descriptor objects with their own module
- `file.fi`: the open file table and the descriptor tables (limit per process: `sched/rlimit.fi`), `fdspace.fi` grows them.
- `pipes.fi`: pipes and FIFOs; callers are `sys/` (read/write, poll, fcntl) and `file.fi` (close).
- `evfd.fi`: eventfd, timerfd, epoll, inotify; `unixsock.fi`: AF_UNIX sockets and shared memory.

Tests: `tools/unterbau` (`t_linuxsurface`, `t_linuxdeep`), `tools/posix`.
