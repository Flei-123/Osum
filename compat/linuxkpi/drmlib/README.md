# drmlib

Linux DRM helper libraries compiled UNMODIFIED from the hash-pinned 6.12.101 tree (`sources.tsv` row `drmtree`,
GPU plan v3 section 5) and run on the linuxkpi shim in a freestanding host binary (no QEMU).

- `units.txt`: the Linux files built for the test (`drm_mm.c`, `rbtree.c`, `list_sort.c`, `dma-fence.c`, `buddy.c`); a unit is added here only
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

Next units: `dma-resv.c`, `drm_exec.c` (need `ww_mutex` and a lock runtime in the test), `xarray.c`/`drm_syncobj.c` (radix-tree node
cache), the scheduler and `drm_gpuvm.c` once the thread/workqueue shim exists (see `docs/GPU-PLAN.md` section 5, roadmap r1413).
