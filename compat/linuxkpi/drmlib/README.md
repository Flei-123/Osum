# drmlib

Linux DRM helper libraries compiled UNMODIFIED from the hash-pinned 6.12.101 tree (`sources.tsv` row `drmtree`,
GPU plan v3 section 5) and run on the linuxkpi shim in a freestanding host binary (no QEMU).

- `units.txt`: the Linux files built for the test (`drm_mm.c`, `rbtree.c`, `list_sort.c`); a unit is added here only
  after it compiles in ladder `drmcore` (`tools/lkpidrm`) and has a test with a reference model.
- `hosttest/libtest.c`: the test. drm_mm runs against a model (no overlap, alignment, refusal only when no aligned
  free range exists, node walk in address order, merged holes, reserve), list_sort against order and stability;
  a library WARN counts as a failure.
- Gate `drmlib` (`tools/drm/drmlib.sh`): fetches the tree by hash (wrong hash refused), builds the units with the
  ladder flags (shim include, real DRM headers from `compat/linuxkpi/units/drm-hdr.txt`), links, runs, and breaks one
  rule per mutant in a COPY of the Linux file (alignment, bounds check, hole bookkeeping, sort stability).
- The test supplies only what the shim has no runtime for yet: `drm_printf`, `_printk`, `lkpi_warn_at`.

Next units (they already compile in `drmcore`): `drm_buddy.c`, `dma-fence.c` (need the shim's real wait/rcu runtime),
then `dma-resv.c`, `drm_exec.c`, the scheduler and `drm_gpuvm.c` once `ww_mutex`, `xarray` and the thread/workqueue
shim exist (see `docs/GPU-PLAN.md` section 5 and the roadmap item r1413).
