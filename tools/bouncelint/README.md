# bouncelint

Static gate: a kernel function that takes the address of the shared socket bounce page
(`inet.bounce(state)`) must also take `mmlock.scratch_lock`. The page is one page for the whole
machine; unlocked receive/send interleaved across tasks mixed octets of different connections.

- Entry point: `bash tools/bouncelint/run.sh` (real tree plus a counter-proof and a control).
- Callers of the page: `kernel/sys/sysfd/sysfdev.fi` (receive), `sysfdstream.sock_io` (send).
