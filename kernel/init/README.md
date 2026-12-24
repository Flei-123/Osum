# kernel/init

Purpose: kernel boot sequence. `stages.fi` registers the steps of each stage (`stage_*.fi`) in `initstage.fi`, which runs them in order from `kmain.fi`. `bootroot.fi` mounts the root and starts the first process.

`bootreclaim.fi` (called from `bootmem.fi`, after the window exists) hands the freed parts of the state region to the frame
allocator.

Step watchdog: `initstage.run` calls every step through `stepwatch.guarded` (`step_run` in `kernel/arch/x86_64/isr.s`). `initstage.add` gives stages 0-3 and 5-9 a 45 s limit, `add_timed` sets another one (`NO_LIMIT` for steps that run by design). Sub-steps in `bootroot.osum` between the root mount and the first spawn run through `stepwatch.sub` (40 s). The boot CPU timer tick (`trap.fi`) redirects an over-limit step to `step_abort`, which returns to the caller; locks the step held stay held.

Boot timing: `/proc/bench` lists every step that took at least 1 ms as `bootstep <stage>.<index> <ms> <function>`
(`fs/procfs/pfstep.fi`), plus `boot.timer_source` (1 = PIT, 2 = ACPI PM, 3 = CPUID, 4 = HPET). The klog clock starts
at `time.init` (stage 0) and the tick count only when a timer runs, so only these step times cover the early stages.

Probe words: `stepspin`, `subspin`, `nostepwatch` (`stepprobe.fi`).

Tests: `tools/stepwatch` (watchdog), `tools/splashdiag` (diagnosis strip).

Self-test stubs:

- Entry points: `bootinit.fi` runs the stages; each `stage_*.fi` exposes `register()`.
- `OSUM_BOOTTESTS=off` replaces the self-test modules `testsched testproc testasync testvec testbus` (here), `r3dtest` (gfx),
  `vtest` (ui/wm) and `ebpftest` (net) with the empty `<name>-stub.fi` twins. A stub must keep the exported names and signatures of its module.
- Default is on, product kernels included: `testsched.clock`/`ticks` still calibrate the TSC, seed the RNG, enable interrupts and
  route the PIT fallback, so a stubbed kernel runs without interrupts (Surface: blue screen after the boot animation; QEMU: irq=4 instead of 239).
  Gate `tools/productboot` (stubbed kernel = counter-proof).
