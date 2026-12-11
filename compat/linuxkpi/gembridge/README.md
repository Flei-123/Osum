# gembridge

Shim-side bridge that makes a Linux `drm_gem_object` a view of one buffer object of the generic GPU core
(`kernel/gfx/drm/gpucore`, GPU plan v3 section 3.2: "GEM handle table: core"). The kernel keeps the handle table
and the dma-buf (PRIME) objects; the shim never owns a second table.

- `shim/include/osum/gembridge.h`: `struct lkpi_gc_ops` (what the kernel provides: create, close, mmap offset,
  PRIME export/import) and the object API (`lkpi_gem_create/get/put`, `lkpi_gem_prime_export/unexport/import`).
- `shim/src/drm_gem_bridge.c`: reference counting (the last put closes the core handle), one dma-buf per object,
  PRIME import of an own export returns the object the shim already knows, leak count at driver exit.
- `hosttest.c`: freestanding host test against a fake core (no QEMU). Gate: `tools/drm/gembridge.sh` (7 mutants,
  each must be caught).

Not done yet (next step): the Firn side. The kernel has to export `lkpi_gc_ops` (`kernel/gfx/drm/gpucore/gcbo.fi`
`create` + `drmgem` + `drmprime`) to the module ABI (like `osum_wifi_ops` in `osum_if.h`), register the loaded
driver through `gcprobe.ensure` and map the Linux `drm_gem_*` / `drm_gem_prime_*` entry points onto this API once
the real `drm_gem.h` compiles on the shim (ladder `drmcore`, `tools/lkpidrm`).
