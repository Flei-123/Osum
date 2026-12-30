# tools/drm

DRM gates and their test programs (`t_*.c`, static musl binaries run inside the guest).

- `run.sh` gate `drm` (the /dev/dri uAPI); `lkpi.sh`, `pause.sh` and the other `*.sh` are its parts or runner gates
  (`tools/qa/runners.tsv`).
- `i915probe.sh` gate `i915probe`: `t_i915.c` measures M5/M6 (`docs/GPU-PLAN.md` section 16) on the device; here it runs
  against the host stand-in `t_i915_fake.c` and is refused cleanly in QEMU. `I915_OUT=<dir>` keeps the device binary
  (`docs/I915-HP-TRIAL.md`).
- `t_drmfiles.c` + `t_shmexport.h`: ring-3 suite of the gate `drmfiles` (`drmfiles.sh`); the header holds the shm -> dma-buf checks.
