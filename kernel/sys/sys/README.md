# kernel/sys/sys

Modules split out of `kernel/sys/sys.fi` (the system call table). `sys.fi` keeps the number map (`const SYS_*`), `entry`, `entry_quick`
and `dispatch`; every function it called into lives here and `sys.fi` keeps one-line wrappers for the exported ones.

| Module | Content |
|---|---|
| `sxbase` | constants shared by `sys.fi` and the modules (number blocks 21..1916, frame offsets) |
| `sxtrace` | `trace_*` helpers, tolerated-absent list, `open_path`, `wg_call`, codec/usb/wechsel calls |
| `sxcalls` | `k13_call`, `handle_call`, `aio_call`/`aio_worker`, `pwr_call`, `late_call` |
| `sxnative` | `native` (capability ABI) and `kbd_call` |
| `sxnet` | `net_call`, `vm_call`, `lc_is_at` |

Gates that grep `const SYS_X: u64 = N` read `bash tools/structure/srcview.sh kernel/sys/sys.fi`, which joins `sys.fi` and this folder and
strips module qualifiers and wrappers (`tools/structure/catprog.sh`). Python tools: `tools/kernel/syscalls.py`.
Open: `dispatch` (~780 lines, one `if number == ...` chain) and the number map are still in `sys.fi`.
