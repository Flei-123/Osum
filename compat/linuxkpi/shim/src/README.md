# shim/src

C runtime of the linuxkpi shim. Wi-Fi (`wifi_*.c`) is the mac80211 *driver API* over the own 802.11 stack; `drm_*.c` is the bochs KMS
shim; `heap*.c`, `string.c`, `printk.c` + `printk_pointer.c` (the `%p` extensions; format string tested by `lkpii915load`), `pci.c`, `resource.c` (regions; `ioremap`/`ioremap_wc`/`ioremap_cache` over the kernel hook `k_ioremap_attr`, one cached
window per cache type), `memtype.c` (x86 memtype helpers for a PAT-only kernel: no MTRRs, `pgprot_*` cache bits),
`bitops.c` are shared base runtime (host check + mutants: `hostbuild.sh`), and so are the
`LKPI_COMMON_SOURCES` (`flags.sh`) both module sets link and the DRM ladders count as provided: `irq.c` (polled IRQ slots),
`dma_mem.c` (DMA mapping, page allocation), `page_map.c` (struct page by frame number, like SPARSEMEM: `page + n` is only valid inside one allocation, use `nth_page`), `pci_dev.c` / `pci_power.c` / `pci_link.c` (config space, capabilities, BAR iomap,
IRQ vector, D-states and saved config space, PCIe link caps), `pci_platform.c` (every `pci_get_*`/`pci_bus_*` lookup: the bound function plus the read-only chipset functions host bridge 00.0 and ISA bridge 1f.0, visible only after a DRM entry hands in `k_platcfg_read`, so other modules never depend on that kernel symbol; writes to them are refused; gates `lkpipci`, `lkpii915load`), `time.c` (jiffies, sleeps and delays; sleeps run timers and,
outside a hold, work items, `cond_resched` runs timers, busy waits (`cpu_relax`, `udelay`) only move the clock because a spinlock may be held; kernel clock reads of 0 or going backwards are ignored), `sg.c` (scatterlists, `dma_map_sgtable`), `task.c` (the one module task behind `current`) and `waitq.c` (wait-queue entries, wake callbacks, bit/var waits), `hrtimer.c` (hrtimers on the jiffy wheel), `tasklet.c` (tasklets on the high-priority work queue), `sched.c` (timers, completions, `schedule`, the
softirq hook through which the Wi-Fi set's NAPI polls RX during sleeps), `workqueue.c` (work queues and delayed work,
`lkpi_work_hold`/`release`), `flow.c` + `flow_switch.c` (the flows deferred work runs on, API in `flow.h`), `lock.c`
(`mutex`, `rw_semaphore`, `down()`), `kmem_cache.c` (object caches; `SLAB_TYPESAFE_BY_RCU` keeps freed objects as they were, i915 looks at them), `slab.c` / `kvmem.c` (DMA pools,
page orders, kv*/vmalloc/kmemdup on the heap), `device.c` (device names, drvdata, refcount, devres, `dev_printk`),
`firmware.c` (registered and kernel-served firmware, `request_firmware*`) and `sysfs.c` (kobjects; sysfs, debugfs and
seq_file are documented no-ops: there is no VFS for them, creation succeeds or returns `-ENODEV` like a kernel built
without `CONFIG_DEBUG_FS`). They include only `lkpi_common.h` and shim
headers, never `wifi.h`.

| File | Job |
|---|---|
| `wifi_dispatch.c` | macplan op -> `ieee80211_ops` call (start, scan, chanctx, sta_state, keys); every op runs with the work scheduler held |
| `wifi_apcaps.c` | records the AP's beacon / probe / association response and hands rates, HT and VHT to the driver when the station enters ASSOC |
| `wifi_glue.c` | the table the kernel calls (`osum_wifi_ops`): tx, rx_take, op, bssid, keys |
| `wifi_txq.c`, `wifi_upcall.c`, `wifi_hw.c`, `wifi_restart.c`, `wifi_diag.c` | TX queues + sequence numbers, rx/tx-status upcalls, hw/sta objects, HW restart (start + add_interface + reconfig_complete like mac80211, nothing removed from the dead firmware; also started from the next op), counters in the kernel log |

Flows: one CPU, no preemption. Every work item and interrupt thread runs on a stack of its own (8 of 128 KiB, in the
module image). A flow gives the CPU away only when it has to wait for a lock, a work item or an interrupt thread; a parked
flow goes on at the next sleep or wait after its blocker is gone. Completion and wait-queue waits poll in place. So the
locks are real: a driver that would deadlock in Linux is reported ("lkpi: deadlock: <who> waits for <lock>, held by
<who>") at once when the waits form a cycle, else after 10 s. A lock call without an error return then faults the module
(`lkpi_halt`, `ud2`), which `kernel/ldr/modguard.fi` turns into a failed call; a flush or `cancel_*_sync` drops the item.

Rules that are easy to break:
- A new work item starts only from the module's own flow: never inside a driver op (`lkpi_work_run` returns while
  `work_hold` is set: in Linux the wiphy mutex keeps them apart, here the item would overlap a pending hcmd, "a command is
  already active") and never inside another item or interrupt thread. Explicit `flush_work`/`flush_workqueue` start what
  they wait for.
- A queue is a real identity: `flush_workqueue` waits for its own items queued before the call, nothing else (running
  every queued item there deadlocked the i915 commit on the HP, 25.12.). Ordered queues and requeued items run one at a time.
- Nothing may block with a `spinlock` held (as in Linux): a parked flow does not save the interrupt flag.
- Entry into the module is serialized by the kernel (FS lock for `/dev/dri`, one `K_WLAN` task for Wi-Fi).
- A module without a periodic tick calls `lkpi_flows_drain()` at the end of init and exit (`driver/`).
- Host tests (`../../hosttest`) link only part of this directory; shim code they exercise must not call into `wifi_glue.c`.

Tests and gates: `tools/lkpiflow` (flows, locks, work queues, interrupt threads; `../../flowtest`), `tools/lkpi80211`
(`lkpi80211`, `lkpiiwl`, `lkpiiwlswap`, `lkpiunload`), `tools/modfault` (the fault the kernel unwinds).
