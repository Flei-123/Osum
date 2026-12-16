# nvmetimeout

NVMe command timeout / controller reset gate (`run.sh`, QEMU NVMe, host-side checks of the serial log).

- `clean` / `lost`: a command whose doorbell is dropped (`nvmelost`) times out on the TSC budget, the controller is reset and the command retried.
- `lostwd` + mutant: the long wait runs with irqs off under the fs lock; `nvme.await` must mark it as a device wait (`devwait.touch`), otherwise the peer CPU reports a hard hang (`nmihard=2`) and resets the box. The mutant kernel (same tree, marks removed) proves the check goes red on the old code.
- Entry: `bash tools/nvmetimeout/run.sh`; gate row `nvmetimeout` in `tools/qa/gates.tsv`; code under test: `kernel/drv/blk/nvme.fi`, `kernel/diag/devwait.fi`.
