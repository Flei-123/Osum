# kernel/init

Purpose: kernel boot sequence. `stages.fi` registers the steps of each stage (`stage_*.fi`) in `initstage.fi`, which runs them in order from `kmain.fi`. `bootroot.fi` mounts the root and starts the first process.

Step watchdog: `initstage.run` calls every step through `stepwatch.guarded` (`step_run` in `kernel/arch/x86_64/isr.s`). `initstage.add` gives stages 0-3 and 5-9 a 45 s limit, `add_timed` sets another one (`NO_LIMIT` for steps that run by design). Sub-steps in `bootroot.osum` between the root mount and the first spawn run through `stepwatch.sub` (40 s). The boot CPU timer tick (`trap.fi`) redirects an over-limit step to `step_abort`, which returns to the caller; locks the step held stay held.

Probe words: `stepspin`, `subspin`, `nostepwatch` (`stepprobe.fi`).

Tests: `tools/stepwatch` (watchdog), `tools/splashdiag` (diagnosis strip).

Self-test stubs:

- Entry points: `bootinit.fi` runs the stages; each `stage_*.fi` exposes `register()`.
- Product kernels (`tools/build-kernel.sh --product`, used by `tools/usbimg/build.sh`, `tools/install/build.sh`, `tools/ota/feed-dev.sh`)
  replace the self-test modules `testsched testproc testasync testvec testbus` (here), `r3dtest` (gfx), `vtest` (ui/wm) and `ebpftest` (net)
  with the empty `<name>-stub.fi` twins. A stub must keep the exported names and signatures of its module.
  `OSUM_BOOTTESTS=on` keeps the real tests in a product build.
- Gates build without `--product`, so they see the real tests.
