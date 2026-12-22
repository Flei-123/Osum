# shim/src

C runtime of the linuxkpi shim. Wi-Fi (`wifi_*.c`) is the mac80211 *driver API* over the own 802.11 stack; `drm_*.c` is the bochs KMS
shim; `heap*.c`, `string.c`, `printk.c`, `pci.c`, `resource.c` (regions; `ioremap`/`ioremap_wc`/`ioremap_cache` over the kernel hook `k_ioremap_attr`, one cached
window per cache type), `memtype.c` (x86 memtype helpers for a PAT-only kernel: no MTRRs, `pgprot_*` cache bits),
`bitops.c` are shared base runtime (host check + mutants: `hostbuild.sh`), and so are the
`LKPI_COMMON_SOURCES` (`flags.sh`) both module sets link and the DRM ladders count as provided: `irq.c` (polled IRQ slots),
`dma_mem.c` (DMA mapping, pages), `pci_dev.c` / `pci_power.c` / `pci_link.c` (config space, capabilities, BAR iomap,
IRQ vector, D-states and saved config space, PCIe link caps), `pci_platform.c` (every `pci_get_*`/`pci_bus_*` lookup: the bound function plus the read-only chipset functions host bridge 00.0 and ISA bridge 1f.0, visible only after a DRM entry hands in `k_platcfg_read`, so other modules never depend on that kernel symbol; writes to them are refused; gates `lkpipci`, `lkpii915load`), `time.c` (jiffies, sleeps and delays; they run timers and,
outside a hold, work items; kernel clock reads of 0 or going backwards are ignored), `sg.c` (scatterlists, `dma_map_sgtable`), `task.c` (the one module task behind `current`) and `waitq.c` (wait-queue entries, wake callbacks, bit/var waits), `hrtimer.c` (hrtimers on the jiffy wheel), `tasklet.c` (tasklets on the high-priority work queue) and `sched.c` (work items, delayed work, timers, completions, `schedule`, `lkpi_work_hold`/`release`, the
softirq hook through which the Wi-Fi set's NAPI polls RX during sleeps), `slab.c` / `kvmem.c` (object caches, DMA pools,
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

Rules that are easy to break:
- One stack runs everything. A work item must never start inside a driver op or inside another work item (`lkpi_work_run` returns while
  `work_hold` is set): in Linux the driver mutex serializes them, here the item would overlap a pending hcmd ("a command is already active").
  Explicit `flush_work`/`flush_workqueue` still run items.
- Host tests (`../../hosttest`) link only part of this directory; shim code they exercise must not call into `wifi_glue.c`.

Tests and gates: `tools/lkpi80211` (`lkpi80211`, `lkpiiwl`, `lkpiiwlswap`, `lkpiunload`).
