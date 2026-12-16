# stepwatch gate

Purpose: `kernel/init/stepwatch.fi` runs every kernel init step (and the guarded sub-steps in `bootroot.osum`) through `step_run` (`kernel/arch/x86_64/isr.s`). The timer tick on the boot CPU aborts a step that runs longer than its limit (`initstage.add_timed`, default 45 s, none for test/late stages): the interrupt frame is redirected to `step_abort`, which unwinds to the `step_run` caller. The kernel splash diagnosis strip (`kernel/gfx/splashdiag.fi`) names the running step, the sub-step, the interrupted instruction and task kind.

Probe words (`kernel/init/stepprobe.fi`): `stepspin` (root-stage step spins forever), `subspin` (guarded sub-step spins forever), `nostepwatch` (watchdog off, counter-proof).

Entry point: `STICK_IMG=<img> /root/jarvis/bin/heavy bash tools/stepwatch/run.sh`.

Registered in `tools/qa/gates.tsv`.
