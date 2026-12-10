# kernel/sys/sys — modules of the syscall table (`kernel/sys/sys.fi`)

`sys.fi` keeps only the entry points (`entry`, `entry_quick`, `dispatch` preamble) and a few
wrappers. Everything else lives here, one file per responsibility (all <= 400 lines).

| Module | Role |
|---|---|
| `sxnumsys`, `sxnumosum`, `sxnumwm`, `sxnumwinfo`, `sxnumdisp` | Leaf modules, constants only: Linux numbers + flags, Osum-native numbers, window-manager numbers, window field numbers, display field numbers |
| `sxnetnum` | Constants of the net/VM/counter call blocks (leaf) |
| `sxbase` | Frame offsets, number ranges, `UNHANDLED` sentinel |
| `sxdfile`, `sxdcore`, `sxdosum` | The `dispatch` chain, cut into three contiguous chunks; each returns `sxbase.UNHANDLED` for a number it does not own. Order matters: the first match wins, exactly as in the former single chain |
| `sxcalls`, `sxnative`, `sxnet`, `sxdev` | Call bodies (aio/pwr, capability natives, net/VM, device calls) |
| `sxtrace` | `-ENOSYS`/failure tracing and path helpers |

Callers: `kernel/kmain.fi` / `kernel/tasks.fi` import `sys.sys`; `kernel/sys/sysgui.fi` imports the
`sxnum*` leaves directly.
Gates that read the number tables use `bash tools/structure/srcview.sh kernel/sys/sys.fi`
(file + this folder). Keep the folder flat so `srcview` sees every file.
Related gates: posix, k15, k11, k14, k18, poll, async, display, a11y, layers, audit.
