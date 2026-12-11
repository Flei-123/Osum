# gpucore: generic GPU core (GPU plan v3, stage G1)

Vendor-neutral GPU objects behind the DRM render node, as driver-private ioctls 0x60-0x68
(`gcuapi.fi`, above the virtio-gpu family 0x41-0x4B): device query, BO create with placement,
VM create/destroy + VM_BIND map/unmap, queue create/destroy/query (guilty state), EXEC with
wait/signal syncobjs. BOs are ordinary GEM objects, so PRIME/dma-buf and GEM_CLOSE work unchanged.

- `gcioctl.fi` dispatch (called from `drmext.run`), `client_gone` (called from `drmclient.release`).
- `gcbridge.fi` kernel side of the linuxkpi GEM bridge (module ABI `k_gc_*`: BO create/close/mmap offset, backend
  register/unregister, job window `k_gc_job_cmd`/`k_gc_va_ptr`; `compat/linuxkpi/gembridge`, gate `gcbridge`), `gcdev.fi` backend hooks (run job, reset queue); `gcprobe.fi` backend registry (add new families here).
- `gcbo.fi` placement, `gcvm.fi` address spaces + bindings + VA translation, `gcqueue.fi` queues,
  `gcjob.fi` job table, `gcsched.fi` in-order scheduling, dependencies, hang timeout, `gcsubmit.fi` EXEC.
- Scheduling has no thread: every generic ioctl pumps it (under fslock).

Backends: `../refgpu` (CPU simulator, boot word `refgpu`). Gate: `tools/drm/gpucore.sh` (`GC_MUTANTS=1`
for mutant kernels). Plan: `docs/GPU-PLAN.md` section 3.1.
