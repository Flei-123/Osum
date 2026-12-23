# kernel/sync

Kernel locks and the TLB shootdown service.

- `atomic.fi`: spin lock table (one cache line per lock in kstate, `L_*` ids), atomics, per-CPU `lock_waiting` cells for the hang report (indexed by the spinning CPU, not by task id).
- `fslock.fi`: the global filesystem lock, re-entrant by task id (`mine`), taken with irqs off; `fslockstat.fi` measures hold times (`/proc/vfscache` fslock.*). `take` hands it out in arrival order (tickets; `try_take` slips past the queue), and a large write gives it up every `HOLD_BUDGET_MS` between two chunks (`sys/sysfd/sysfdsplit.fi`), unless its open file is shared or appending.
- `irqlock.fi`, `fdlock.fi`, `fqlock.fi`, `vgpulock.fi`: wrappers for the other lock ids. `tlbserve.fi`: shootdown requests are served inside every spin loop.

Invariant: a CPU that waits for a lock (or holds the fs lock) runs with irqs off, so its tick/heartbeat stops. A long device wait under such a lock (NVMe flush, ATA/AHCI/USB polling) must call `devwait.touch()` (`kernel/diag/devwait.fi`), otherwise the hang detector reads the silent CPU as dead and resets the box.

Gates: `fsstall` (worst latency under write load), `nmi` (hang report incl. lock owner/waiter lines), `nvmetimeout` (long NVMe wait is not a hang, counter-proof with a mutant kernel).
