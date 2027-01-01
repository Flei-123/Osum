# kernel/sync

Kernel locks and the TLB shootdown service.

- `atomic.fi`: spin lock table (one cache line per lock in kstate, `L_*` ids), atomics, per-CPU `lock_waiting` cells for the hang report (indexed by the spinning CPU, not by task id).
- `fslock.fi`: the global filesystem lock, re-entrant by task id (`mine`), taken with irqs off; `fslockstat.fi` measures hold times (`/proc/vfscache` fslock.*).
- `irqlock.fi`, `fdlock.fi`, `fqlock.fi`, `vgpulock.fi`: wrappers for the other lock ids. `tlbserve.fi`: shootdown requests are served inside every spin loop.
- `guilock.fi`: how `sys_wm`/`sys_wig` take the GUI lock: short spin, then sleep (the window server holds it for milliseconds). Gate: `tools/idleapps`.
- `winready.fi`: per task slot "one of your windows has an event"; `WM_WAIT` (ui/wm/wmwait.fi) and `poll()` on a `WM_EVENTFD` descriptor (sys/sysevent.fi) read it. Gate: `tools/wayland/input.sh` section 10.
- `bulklock.fi`: the sleeping lock of the writers. The long file system writers (large write, `fsync`, `sync`) queue on it before `fslock`, so only one of them spins on or holds the fs lock. A waiter past 50 ms gets the next turn (no starvation); past 30 s it logs one warning with the owner pid (`bulk` in klog). Only for callers that hold no spin lock and no per-CPU buffer; whoever moves a shared file offset for one call takes it first. Readers still spin on `fslock`: their per-CPU buffers (`nameb`, `blockb`, `satzpuffer`, `widebuf`) rule out sleeping. Gate: `tools/fsstall`.

Invariant: a CPU that waits for a lock (or holds the fs lock) runs with irqs off, so its tick/heartbeat stops. A long device wait under such a lock (NVMe flush, ATA/AHCI/USB polling) must call `devwait.touch()` (`kernel/diag/devwait.fi`), otherwise the hang detector reads the silent CPU as dead and resets the box.

Gates: `nmi` (hang report incl. lock owner/waiter lines), `nvmetimeout` (long NVMe wait is not a hang, counter-proof with a mutant kernel).
