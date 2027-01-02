# drmrt

Generic kernel runtime the DRM libraries and drivers call, written for the serialized shim (cooperative flows, no
preemption, no second CPU). Wi-Fi has its own copy of the neighbouring pieces in `../src/wifi_*.c`; this directory is
the DRM side and is built like driver units (it includes real DRM-family headers such as `ww_mutex.h`), with warnings on.

| File | Provides | Rule that holds only because the shim is serialized |
|---|---|---|
| `ww_mutex.c` | `ww_mutex_lock/_interruptible/_trylock/unlock` | wait-die of `kernel/locking/ww_mutex.h`: a younger context that holds locks gets `-EDEADLK`, the same context twice `-EALREADY`; a wait parks the flow (`../src/flow.h`); one that can never end faults the module rather than return without the lock |
| `rcu.c` | `call_rcu`, `synchronize_rcu`, `rcu_barrier`, `lkpi_rcu_flush` | callbacks are queued and run at the next grace-period call, never inside `call_rcu` |
| `bitmap.c` | `find_next_bit`, `find_next_zero_bit`, `bitmap_weight/andnot/intersects/subset/shift_right/from_arr32`, `bitmap_find_free_region/release_region` | plain bit loops; bits above `nbits` are never read or written |
| `strlib.c` | `strchr/strrchr/strnchr/strcpy/strlcat/strscpy/strsep/strim`, `match_string`, `memchr_inv`, `memset32/64`, `bsearch`, `kstrtoull/ll/ul/int/uint/u32/u16/u8/bool` | follows lib/string.c and lib/kstrtox.c: terminator rules, `-E2BIG`/`-ERANGE`/`-EINVAL`, one trailing newline accepted; the Wi-Fi runtime has its own `memchr_inv`/`bsearch` copies, so the two sets are never linked into one binary |
| `notifier.c` | `atomic_/blocking_notifier_chain_register/unregister`, `*_call_chain` | one list per head, highest priority first, equal priorities in registration order, a `NOTIFY_STOP_MASK` return ends the walk; no locking (serialized shim) |
| `uaccess.c` | `copy_from_user/copy_to_user` (+ atomic/non-temporal variants), `lkpi_access_ok`, `memdup_user_nul`, `kstrtobool_from_user` | while a system call is served the kernel copies and checks the range (`user_call.c`), else plain memory; the Linux contract holds either way |
| `i2c.c` | `i2c_add_adapter`, `i2c_add_numbered_adapter`, `i2c_del_adapter`, `i2c_get_adapter/put_adapter`, `i2c_transfer`, `__i2c_transfer` | adapter registry without client/driver matching; the quirk checks and the -EAGAIN retry rule of i2c-core-base.c; one mutex per adapter |
| `irq_work.c` | `irq_work_queue`, `irq_work_sync` | there is no interrupt context to defer into: queued work runs at once |
| `xarray_rt.c` | `lkpi_xarray_init` | starts the unmodified `lib/radix-tree.c` (node cache, preload), which is linked as a tree unit (`LKPI_DRM_RT_TREE_UNITS`): `lib/idr.c` stands on its internals (`idr_get_free`, `__radix_tree_*`) |
| `cpuhp.c` | `__cpuhp_setup_state` | one CPU that never goes away: no callback ever runs (radix-tree registers a dead-CPU hook) |
| `workers.c` | `kthread_create_worker`, `kthread_queue_work`, `kthread_flush_work/_worker`, `kthread_cancel_work_sync`, `kthread_destroy_worker`, `queue_rcu_work`, `cpu_latency_qos_*`, `cpufreq_cpu_get/put` | worker items drain through one shim work item per worker; flush and cancel wait for it, also when it waits for a lock; no cpuidle/cpufreq governor |
| `sscanf.c` | `vsscanf`, `sscanf` | `%d/%i/%u/%x/%o` with `h/hh/l/ll`, `%s`, `%c`, `%n`, `%%` and field widths; unsupported conversions end the scan cleanly |
| `int128.c` | `__udivmodti4`, `__udivti3`, `__divti3` | freestanding 128-bit division helpers emitted by GCC for i915 frequency/clock math |
| `arch_x86.c` | `boot_cpu_data`, `boot_cpu_has`, `pat_enabled`, `clflushopt`, `wbinvd_on_all_cpus`, `kernel_fpu_begin/end`, `tsc_khz`, `oops_in_progress`, `init_utsname`, `video_*`, `dmi_*` | single-CPU x86 metadata (CLFLUSH+PAT, no XMM4_1 in kernel), real DMI substring/callback matching |
| `intel_stolen.c` | `intel_graphics_stolen_res`, `lkpi_intel_stolen_reserve` | Linux's early quirk (GGC + BSM of the GPU, Sandy Bridge and later), run by `drvmain.c` before the probe; gate `lkpii915load` |
| `pci_extra.c` | `pci_bus_resource_n`, `pci_rebar_*`, `pci_resize/release_resource`, `pci_bus_alloc_resource`, `pcibios_align_resource`, `intel_gmch_*` | no dynamic BAR resize or legacy Gen2-5 GMCH AGP bridge (`intel_gmch_probe` reports absent) |
| `acpi_rt.c` | `acpi_dev_get/free_resources`, `acpi_device_handle`, `acpi_find_child_device`, `acpi_fwnode_handle`, `acpi_get_handle`, `register/unregister_acpi_notifier`, `i2c_acpi_*` | blocking notifier chain for ACPI events; AML device lookups report absent (`AE_NOT_FOUND` / 0 resources) |
| `devmodel.c` | `device_*`, `class_create/destroy`, `bus_*`, `driver_register/unregister`, `device_link_*`, `component_*`, `platform_device_*`, `auxiliary_device_*`, `register/unregister_chrdev`, `relay_*` | in-module registries for child devices, links, components, char-dev majors and CONFIG_RELAY=n |
| `files.c` | `anon_inode_getfile/getfd`, `get/put_unused_fd*`, `fd_install`, `fget`, `fput`, `get_file*`, `fdget/fdput`, `*_llseek`, `compat_ptr_ioctl`, `call_mmap`, `copy_to/from_iter*`, `capable` | reference-counted file/inode objects; descriptors of the calling process, else a module table |
| `mm_pages.c` | `folio_*`, `folio_batch_*`, `Set/ClearPageReclaim`, `PageWriteback`, `trylock/unlock_page`, `kmap/kunmap*`, `memcpy_to/from_page/folio`, `pagefault_*` | folio = head `struct page` over `src/dma_mem.c` contiguous page arrays |
| `shmem.c` | `shmem_file_setup*`, `shmem_read_mapping_page_gfp`, `shmem_read_folio_gfp`, `find_lock_page`, `mapping_*` | real page-backed shmem store attached to `anon_inode` files; frees pages on release/`fput` |
| `vmap.c` | `vmap`, `vmap_pfn`, `vunmap`, `shrinker_*`, `register_*_notifier`, `totalram_pages`, `si_meminfo`, `set_pages_*`, `mmu_interval_*`, user-VMA hooks | direct pointer for contiguous cached pages, else a kernel mapping of the pages themselves (`k_vmap`); userptr hooks report `-EOPNOTSUPP` |
| `dmabuf.c` | `dma_buf_export`, `dma_buf_fd`, `dma_buf_get`, `dma_buf_put`, `dma_buf_attach/detach`, `dma_buf_map/unmap_attachment`, `dma_buf_vmap/vunmap`, `dma_buf_begin/end_cpu_access` | real dma-buf lifecycle backed by `files.c` anon_inode + `dma_resv`; begin_cpu_access waits for the rendering, as in Linux |
| `dmabuf_file.c` | `lkpi_dmabuf_mmap/llseek/poll/ioctl` | the descriptor as a process uses it: mmap, size, readiness, `DMA_BUF_IOCTL_SYNC`, sync file export/import |
| `gem.c` | `lkpi_drm_gem_bind/unbind`, `lkpi_drm_gem_object_init/release`, `lkpi_drm_gem_dumb_map_offset`, `lkpi_drm_gem_core` | GEM objects stored in buffers of the generic GPU core (`osum/drmgem.h`); everything else about GEM is the unmodified `drm_gem.c` |
| `pseudo_fs.c` | `init_pseudo`, `simple_pin_fs`, `alloc_anon_inode`, `iput`, `kern_unmount` | the DRM pseudo file system is only the source of anonymous inodes |
| `kms_client.c` | `lkpi_kms_client_attach` | an in-kernel DRM client (the API fbdev emulation uses) lights up the first KMS device and hands its buffer to the kernel as the panel (`k_panel_attach`); the kernel paints without calling back; every commit of it is followed by `lkpi_intel_front_writes` (gate `kmsclient`, `tools/kmsclient`) |
| `kms_heads.c` | `lkpi_kms_primary`, `lkpi_kms_heads_*`, `lkpi_kms_report` | which output is the kernel's screen (the built-in panel), a buffer (test card) for every further output, one log line per connector |
| `kms_mirror.c` | `lkpi_kms_mirror` | every further output scans out the screen's buffer, scaled to its mode (plane scaler); no hardware pointer while mirroring |
| `kms_card.c` | `lkpi_kms_paint_card` | the test card |
| `kms_buffer.c` | `lkpi_kms_buffer_create/map/destroy` | a scan-out buffer of the in-kernel client with a write-combined CPU view (screen and pointer) |
| `kms_cursor.c` | `lkpi_kms_cursor_attach/detach` | lights the cursor plane once and gives its image to the kernel (`k_cursor_attach`); the kernel moves the plane through the driver hook `place_cursor`, which runs outside the serialization and may only write registers |
| `intel_frontbuffer.c` | `lkpi_intel_front_writes` | keeps i915's FBC and PSR off while the CPU paints the scan-out buffer, through the driver's own SET_DOMAIN call |
| `file_ops.c` | `lkpi_drm_files_attach/detach` | `/dev/dri` of a render driver (kernel `gfx/drm/modfile`): open/ioctl/mmap/read/poll/release through the Linux `file_operations`; a core-backed buffer maps only with a handle to it; `OSUM_DRMF_HEAP` answers the heap bytes shown in `/proc/gpu` |
| `user_call.c` | `lkpi_user_copy`, `lkpi_user_fd_*` | while a process's system call is served, `copy_*_user` is checked by the kernel against that process and descriptors are the process's own |
| `map_capture.c` | `vmf_insert_pfn_prot`, `apply_to_page_range`, `lkpi_map_capture` | fault handlers are run for every missing page at mmap time; the pages may lie anywhere, the kernel gets them as a list |
| `drm_main.c` | module entry of the base module `linuxkpi` for DRM drivers | starts the runtime, then the init functions of the Linux modules linked into it, in Linux order |

The Linux DRM core (`LKPI_DRM_CORE_NAMES` in `../../flags.sh`: drv, file, ioctl, auth, lease, gem, prime, syncobj, vblank, mode_config, ...) is compiled
unmodified next to these files; never add a function or structure of it here. Hooks are declared in `../include/osum/drmrt.h`. kv*/`kmemdup` come from
the shared runtime (`../src/kvmem.c`). `find_next_bit`, `synchronize_rcu` are also defined by the Wi-Fi runtime, so the two sets are never linked into one
binary (`LKPI_DRM_RT_UNITS` is the DRM list).

Tests: gate `drmlib` (`tools/drm/drmlib.sh`, `../../drmlib/hosttest`, mutants per file), gate `linuxkpi` (bochs with `kms_client.c`), gate `gcbridge`
(`gem.c`, `files.c`, `dmabuf.c` under the Linux core). Callers: the base module of every DRM driver (`../../build.sh`).
