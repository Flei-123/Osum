# module/store/thcmod

Helper files of the `intelthc` store module (`module/store/intelthc.fi`), split out to keep the module file small.
`tools/module/build.sh --libdir module/store/thcmod` makes them importable as `thcmod.<file>`.

| File | Job |
|---|---|
| `log.fi` | boot log lines (gates `thc` and `drvfeed` match the text) |
| `rings.fi` | RX/TX ring memory (frame runs, PRD refill, drain loop with a frame handler); the TX run also holds the contact work area |
| `stats.fi` | RX/TX/report-id counters, first-RX/first-input lines, periodic `stats` line in `/var/log/klog` |
| `fingers.fi` | heatmap report -> `lib/ipts` contacts/slots -> `k_input_touch` (last call of a frame flushes) |
| `sim.fi` | QEMU sim: descriptor, pen report, foreign report and a two-finger heatmap sequence in the RX ring |

Tests: `bash tools/thc/run.sh` (QEMU sim), `bash tools/ipts/run.sh` (library).
