# kernel/init

Purpose: kernel boot sequence. `stages.fi` registers the steps of each stage (`stage_*.fi`) in `initstage.fi`, which runs them in order from `kmain.fi`. `bootroot.fi` mounts the root and starts the first process.

Step watchdog: `initstage.run` calls every step through `stepwatch.guarded` (`step_run` in `kernel/arch/x86_64/isr.s`). `initstage.add` gives stages 0-3 and 5-9 a 45 s limit, `add_timed` sets another one (`NO_LIMIT` for steps that run by design). Sub-steps in `bootroot.osum` between the root mount and the first spawn run through `stepwatch.sub` (40 s). The boot CPU timer tick (`trap.fi`) redirects an over-limit step to `step_abort`, which returns to the caller; locks the step held stay held.

Probe words: `stepspin`, `subspin`, `nostepwatch` (`stepprobe.fi`).

Tests: `tools/stepwatch` (watchdog), `tools/splashdiag` (diagnosis strip).
