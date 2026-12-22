# drmlib

Linux DRM helper libraries compiled UNMODIFIED from the hash-pinned 6.12.101 tree (`sources.tsv` row `drmtree`,
GPU plan v3 section 5) and run on the linuxkpi shim in a freestanding host binary (no QEMU).

- `units.txt`: the Linux files built for the test (`drm_mm.c`, `rbtree.c`, `list_sort.c`, `dma-fence.c`, `dma-fence-array.c`, `dma-fence-chain.c`, `buddy.c`,
  `dma-resv.c`, `drm_exec.c`, `xarray.c`); a unit is added here only
  after it compiles in ladder `drmcore` (`tools/lkpidrm`) and has a test with a reference model.
- `hosttest/libtest.c` (runtime glue, drm_mm, list_sort), `hosttest/fencetest.c` (dma-fence), `hosttest/buddytest.c` (buddy allocator),
  `hosttest/drmtest.h` (shared check interface): the tests. drm_mm runs against a model (no overlap, alignment, refusal only when no aligned
  free range exists, node walk in address order, merged holes, reserve), list_sort against order and stability;
  a library WARN counts as a failure.
- Gate `drmlib` (`tools/drm/drmlib.sh`): fetches the tree by hash (wrong hash refused), builds the units with the
  ladder flags (shim include, real DRM headers from `compat/linuxkpi/units/drm-hdr.txt`), links, runs, and breaks one
  rule per mutant in a COPY of the Linux file (alignment, bounds check, hole bookkeeping, sort stability).
- The test supplies only what the shim has no runtime for yet: `drm_printf`, `_printk`, `lkpi_warn_at`.

dma-fence: signal/callback state machine, refusal of a second signal and of a callback on a signaled fence, error status,
release on the last put, timed wait with a stand-in scheduler that signals during the sleep; 4 mutants of `dma-fence.c`.

drm_buddy: the allocator is `drivers/gpu/buddy.c` in this tree (the pin `drmtree` carries it; `drm_buddy.c` is only its printing
wrapper). `buddytest.c` runs it on a 1000-page space (6 root blocks) against a page-ownership model: blocks never overlap or leave
the space, stay aligned to their own size, honour range and contiguity, refuse only when the request cannot fit, account the free
space exactly after every step, and a full free merges back to exactly one block per root; 5 mutants of `buddy.c` (merge, both
accounting sites, root count, child offset). The slab (`kmem_cache_*`) is a recycling stand-in in the test, `cond_resched` and the
compiler's `__popcountdi2` come from the test runtime too.

dma-resv + ww_mutex: `wwtest.c` tests the shim's ww_mutex (`shim/drmrt/ww_mutex.c`, wait-die rules, a hook plays "the other context")
through `dma_resv_lock`; `resvtest.c` tests `dma-resv.c`: which fences a usage class sees, `dma_resv_test_signaled`, replacement rules
(same context + equal-or-stronger usage, signaled fences), wait with a signal during the sleep, copy, reference counts; 3 mutants of
`dma-resv.c`, 3 of `ww_mutex.c`. `exectest.c` runs `drm_exec.c` on real `drm_gem_object`s: lock set, the restart after a contention
with an older rival ticket (exactly one extra round, contended object locked first), duplicates; 2 mutants. `xatest.c` runs
`lib/xarray.c` against a flat model on indices of every tree height (store/load/erase, ordered walk, marks, `xa_alloc`, nodes back
in the slab); 2 mutants. `fencesettest.c` runs `dma-fence-array.c` (all/any) and `dma-fence-chain.c` (a node is signaled only with
all earlier ones); 2 mutants. `rtmisctest.c` tests our own small runtime `shim/drmrt/bitmap.c` (weight, set algebra, shift, region allocation, 32-bit import) and `notifier.c` (priority order, equal priorities in registration order, NOTIFY_STOP) on sizes with a tail (130 bits); 6 mutants. `strlibtest.c` tests `shim/drmrt/strlib.c` (search/copy rules, bounded copies, kstrto* error split and edges, bsearch) and the guid helpers of `linux/uuid.h`; 6 mutants; `cstub.c` supplies the C library leaves a freestanding host binary lacks. `slabstub.c` is the recycling `kmem_cache` the tests share (the arena never gives memory back).

The runtime these units link against is `shim/drmrt` (ww_mutex, rcu, bitmap, irq_work) plus `shim/src/kvmem.c` of the shared runtime, compiled with the units; the test
adds only what a host binary has to fake: the scheduler stand-in (`fencetest.c`), the slab, `drm_gem_object_free` (the DRM core's), the
two radix-tree.c pieces xarray.c leans on (`radix_tree_node_cachep`, `radix_tree_node_rcu_free`).

The DRM core itself (device, files, GEM, PRIME, syncobj, vblank) is not linked here: it needs the whole base module and is tested through a
driver on it (gate `gcbridge`, `../gembridge/qemu/drmcheck.c`). The gate compiles every object once; a mutant compiles only the changed file
and replaces that object in the link.

Next units: the scheduler and `drm_gpuvm.c` once the thread/workqueue shim exists (see `docs/GPU-PLAN.md` section 5, roadmap r1413).
