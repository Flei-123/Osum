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

- `shim/src/drm_gc_kernel.c`: `lkpi_gc_kernel_ops`, the `lkpi_gc_ops` that talk to the kernel's generic core through the
  module ABI (`k_gc_gem_create/close/mmap_offset`; the kernel returns positive errnos and 64-bit outputs, the adapter
  negates and narrows), plus `lkpi_gc_backend_register/unregister` (a DRM driver module becomes the backend of the core).
  PRIME export/import return -ENOSYS: the kernel side does not export them yet.
- `kerneltest.c`: host test of that adapter against a fake kernel that mirrors `gcbridge.fi` (same gate, 3 more mutants).
- Kernel side: `kernel/gfx/drm/gpucore/gcbridge.fi` (hooks in `kernel/lib/ksym.fi`, init in `kernel/bus/drvstore.fi`).

Not done yet: a QEMU gate with a linuxkpi fake driver (BO create, mmap, exec through the core, counter-proof with a
mutant kernel), PRIME over the module ABI, and mapping the Linux `drm_gem_*` / `drm_gem_prime_*` entry points onto this
API once the real `drm_gem.h` compiles on the shim (ladder `drmcore`, `tools/lkpidrm`).
