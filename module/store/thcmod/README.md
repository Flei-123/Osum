# module/store/thcmod

Helper files of the `intelthc` store module (`module/store/intelthc.fi`), split out to keep the module file small.
`tools/module/build.sh --libdir module/store/thcmod` makes them importable as `thcmod.<file>`.

| File | Job |
|---|---|
| `pollrate.fi` | active/idle rate of the kernel poll hook |
| `say.fi` | one klog line per `k_puts` (`k_dec`/`k_hex` reach only the serial port, numbers would be missing from klog) |
| `fnaddr.fi` | code address of a Firn function for `k_poll_reg` (also used by `ctxpoll.fi`) |
| `log.fi` | boot log lines (gates `thc` and `drvfeed` match the text) |
| `regs.fi` | register snapshot (controller words, both RX channels with head/tail/status/counters) logged with every stats block |
| `rings.fi` | RX/TX ring memory (frame runs, PRD refill, drain loop with a frame handler); the TX run also holds the contact work area |
| `stats.fi` | RX/TX/report-id counters, first-RX/first-input lines, periodic `stats` line in `/var/log/klog` |
| `fingers.fi` | heatmap report -> `lib/ipts` contacts/slots -> `k_input_touch` (last call of a frame flushes) |
| `touchdiag.fi` | multi-finger and refusal diagnostics: frames with 2+ contacts (geometry), refused `k_input_touch` records (reason code), `touch frames= maxc= multi= refused= rc=` line in the stats block |
| `sim.fi` | QEMU sim: descriptor, pen report, foreign report and a two-finger heatmap sequence in the RX ring |

Tests: `bash tools/thc/run.sh` (QEMU sim), `bash tools/ipts/run.sh` (library).
