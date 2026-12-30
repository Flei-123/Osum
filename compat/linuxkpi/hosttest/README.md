# hosttest

Static host binaries (`ld -static -nostdlib`, raw syscalls) that run the linuxkpi shim without QEMU.

| File | Tests | Built by | Gate |
|---|---|---|---|
| `harness.c` | bochs DRM shim against a fake kernel ABI and fake Bochs device | `compat/linuxkpi/hostbuild.sh` | `linuxkpi` |
| `fake_intel.c/h`, `fake_fwstore.c/h` | the harness as an Intel machine (`kbl`, `tgl`: ids, stolen memory, host bridge, BAR addresses) and as the firmware store (`fw=<dir>`) | linked by `lkpi_link_harness` | `lkpii915load` |
| `fake_opregion.c/h` | a made-up OpRegion and VBT with an eDP and a Type-C DisplayPort (`opregion=vbt`, `rvda`, `badvbt`) | linked by `lkpi_link_harness` | `lkpii915load` |
| `fake_files.c/h`, `gem_paths.c/h` | the kernel's `/dev/dri` routing with one client process, and what Mesa does with i915 buffers (option `gem`): map scattered pages, dma-buf map/size/poll/sync | linked by `lkpi_link_harness` | `lkpii915load` |
| `gem_leak.c/h`, `fake_gpu.sh` | client lifetimes (option `leak`): 1000 times open, set up, draw, close; the module heap must not grow. `fake_gpu.sh` patches i915 copies so a request completes at once | `gem_leak.c` by `lkpi_link_harness`, `fake_gpu.sh` by the gate | `lkpii915leak` |
| `format_report.c/h` | the shim's `%p` extensions as a driver logs them | linked by `lkpi_link_harness` | `lkpii915load` |
| `fake_frames.c/h` | the kernel's frame allocator and page windows (`k_frames`, `k_vmap`): scattered frames really appear in one piece, refused calls are counted | linked by `lkpi_link_harness` | `lkpii915load`, `gcbridge` |
| `fake_ports.c/h` | an empty I/O port bus: emulates the `in`/`out` instructions a module may use in ring 0 (i915 VGA registers) | linked by `lkpi_link_harness` in `drmobjs.sh` | `lkpii915load`, `gcbridge` |
| `inlines.c` | shim header inlines (list splice/rotate, atomic64, vma flags, min_not_zero, nsecs_to_jiffies) with 4 header mutants | `inline_check` in `compat/linuxkpi/hostbuild.sh` | `linuxkpi` |
| `heap_harness.c`, `heap_caches.c`, `wifi_heap_stub.c` | page-run heap, object caches (a freed `SLAB_TYPESAFE_BY_RCU` object stays readable), size-class stub heap used by the wifi harnesses | `build_heap` in `wifibuild.sh` | `lkpi80211` |
| `wifi_harness.c` | mac80211 object layer, op dispatch, upcalls, skb pool against a fake driver | `build_wifi` | `lkpi80211` |
| `wifi_rt_harness.c` | shim runtime: dma, pages, work, timers, napi, time, firmware | `build_wifi_rt` | `lkpi80211` |
| `rt_deferred_paths.c`, `rt_check.h` | wait queues, hrtimers, tasklets, completions, `schedule` on the real `sched.c`/`time.c` (linked into the `wifi_rt_harness.c` binary) | `build_wifi_rt` | `lkpi80211` |
| `rt_sg_tables.c` | scatterlist tables of several arrays: nothing stays behind after `sg_free_table`, also when the driver ended the table early (same binary) | `build_wifi_rt` | `lkpi80211` |
| `rt_poll_paths.c` | busy waits on jiffies with `cpu_relax`/`cond_resched` (same binary) | `build_wifi_rt` | `lkpi80211` |
| `pci_harness.c` | shared PCI runtime (`pci_dev.c`, `pci_power.c`, `pci_link.c`) on a fake config space | `tools/lkpipci/run.sh` | `lkpipci` |
| `hostrt.h` | shared freestanding runtime (raw syscalls, counting `kzalloc`, `check()`, `_start`) of the DRM host tests | included by `../gembridge/hosttest.c`, `../drmlib/hosttest/libtest.c` | `gembridge`, `drmlib` |
| `wifi_rtw_sizes_harness.c`, `rtw89_sizes.c` | allocation sizes the pinned rtw89 driver asks of the shim (private area, vif/sta/txq/chanctx data, RX ring skbs) | `build_wifi_rtw_sizes` | `tools/lkpi80211/rtw89.sh` |

`rtw89_sizes.c` is only compiled (against the pinned driver tree, never linked); the gate reads its symbol sizes with `nm -S` and passes them to the sizes harness as `-D` defines, so a bumped tree pin changes the numbers without touching the test.
`screen.py` dumps a QEMU screen for the bochs gate.
