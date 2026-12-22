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

- `qemu/`: the fake DRM driver and `build.sh` (base module + driver -> signed store package). `fakegc.c`: a `drm_device` on the unmodified
  Linux DRM core that binds a QEMU pci-testdev, keeps its GEM objects in core buffers and registers as the core's backend; `engine.c`: runs the
  refgpu command stream on the CPU; `drmcheck.c`: opens the device twice and checks files, authentication, handles, flink, PRIME and sync objects
  through `ioctl`; `vblankcheck.c`: the vblank state machine. Gate `gcbridge` (`tools/drm/gcbridge.sh`): the checks on the host (6 shim mutants) and
  in QEMU, there also the whole `tools/drm/t_gpucore.c` suite; counter-proofs: no module loaded, module unloaded again, mutant kernel whose
  register hook refuses.
- Job window for a backend's run hook: `k_gc_job_cmd` (command buffer VA and size of the job) and `k_gc_va_ptr` (kernel
  pointer for a GPU VA of the job's VM, 0 = GPU page fault); the core itself never looks at command buffers.

- `shim/drmrt/gem.c` (`osum/drmgem.h`): `lkpi_drm_gem_object_init/release` make a Linux `drm_gem_object` whose storage is a core buffer. Handles,
  names and PRIME are the unmodified `drm_gem.c`/`drm_prime.c`.

Not done yet: PRIME descriptors across the module ABI (`k_gc_*` has no export/import, see `docs/GPU-PLAN.md` M6): a dma-buf of a driver lives inside
its module, another process cannot receive it.
