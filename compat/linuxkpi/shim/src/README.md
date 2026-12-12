# shim/src

C runtime of the linuxkpi shim. Wi-Fi (`wifi_*.c`) is the mac80211 *driver API* over the own 802.11 stack; `drm_*.c` is the bochs KMS
shim; `heap*.c`, `string.c`, `printk.c`, `pci.c`, `resource.c`, `bitops.c` are shared base runtime.

| File | Job |
|---|---|
| `wifi_dispatch.c` | macplan op -> `ieee80211_ops` call (start, scan, chanctx, sta_state, keys); every op runs with the work scheduler held |
| `wifi_apcaps.c` | records the AP's beacon / probe / association response and hands rates, HT and VHT to the driver when the station enters ASSOC |
| `wifi_sched.c` | work items, delayed work, timers, completions; `lkpi_work_hold`/`release` |
| `wifi_time.c` | jiffies, sleeps and delays (they run timers and, outside a hold, work items) |
| `wifi_glue.c` | the table the kernel calls (`osum_wifi_ops`): tx, rx_take, op, bssid, keys |
| `wifi_txq.c`, `wifi_upcall.c`, `wifi_hw.c`, `wifi_restart.c`, `wifi_diag.c` | TX queues + sequence numbers, rx/tx-status upcalls, hw/sta objects, HW restart replay, counters in the kernel log |

Rules that are easy to break:
- One stack runs everything. A work item must never start inside a driver op or inside another work item (`lkpi_work_run` returns while
  `work_hold` is set): in Linux the driver mutex serializes them, here the item would overlap a pending hcmd ("a command is already active").
  Explicit `flush_work`/`flush_workqueue` still run items.
- Host tests (`../../hosttest`) link only part of this directory; shim code they exercise must not call into `wifi_glue.c`.

Tests and gates: `tools/lkpi80211` (`lkpi80211`, `lkpiiwl`, `lkpiiwlswap`, `lkpiunload`).
