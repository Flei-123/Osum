# refgpu: reference GPU backend (simulator)

CPU-executed command stream for the generic core (`../gpucore`); template for later native
backends (own GPU). Enabled by the boot word `refgpu` (`gcprobe.ensure` -> `refgpu.probe`).

- `refgpu.fi` identity (vendor 0x4F53, 40-bit VA, engine classes render+copy) and reset hook.
- `refexec.fi` interpreter: NOP, STORE, FILL, COPY, HANG (stuck engine, reset by the scheduler
  timeout), END. Every address goes through the queue's VM, an unbound address is a GPU fault.

Gate: `tools/drm/gpucore.sh` (guest program `tools/drm/t_gpucore.c`).
