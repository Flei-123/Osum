# drmrt

Generic kernel runtime the DRM libraries and drivers call, written for the serialized shim (one flow of control, no
preemption, no second CPU). Wi-Fi has its own copy of the neighbouring pieces in `../src/wifi_*.c`; this directory is
the DRM side and is built like driver units (it includes real DRM-family headers such as `ww_mutex.h`), with warnings on.

| File | Provides | Rule that holds only because the shim is serialized |
|---|---|---|
| `ww_mutex.c` | `ww_mutex_lock/_interruptible/_trylock/unlock`, `__mutex_init` | wait-die of `kernel/locking/ww_mutex.h`: a younger context that holds locks gets `-EDEADLK`, the same context twice `-EALREADY`; a wait is only possible through `lkpi_ww_wait_hook` (the holder "runs" there), without a hook it fails with a WARN instead of hanging |
| `rcu.c` | `call_rcu`, `synchronize_rcu`, `rcu_barrier`, `lkpi_rcu_flush` | callbacks are queued and run at the next grace-period call, never inside `call_rcu` |
| `bitmap.c` | `find_next_bit`, `find_next_zero_bit` | plain loops |
| `irq_work.c` | `irq_work_queue`, `irq_work_sync` | there is no interrupt context to defer into: queued work runs at once |
| `xarray_rt.c` | `radix_tree_node_cachep`, `radix_tree_node_rcu_free`, `idr_destroy`, `lkpi_xarray_init` | slab cache + zeroed RCU recycle for unmodified `lib/xarray.c`/`lib/idr.c` |

Hooks are declared in `../include/osum/drmrt.h`. kv*/`kmemdup` come from the shared runtime (`../src/kvmem.c`,
`LKPI_DRM_RT_SHARED`). The symbols `find_next_bit`, `synchronize_rcu` are also defined by the Wi-Fi runtime, so the two sets are
never linked into one binary (`LKPI_DRM_RT_UNITS` in `../../flags.sh` is the
DRM list; `treeprobe.sh` counts these symbols as provided for the DRM ladders).

Tests: gate `drmlib` (`tools/drm/drmlib.sh`, `../../drmlib/hosttest/wwtest.c` and the library tests that sit on top of it) with
mutants of `ww_mutex.c`. Callers: the drmlib host test now, the i915/amdgpu modules later.
