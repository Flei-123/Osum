# lib/gpu/intel

Native Intel GPU library (Gen9 flip/blit/render, Gen11/12 display flip): pure register/command logic with MMIO passed in as
function pointers, so the same code runs in the kernel and in host oracles.

- Generations: `ids` + `idsgen12` (PCI id to generation), `dispmap` (per-generation transcoder/pipe/plane registers, selected at probe), `scanout` (plane control sanity), `nativepolicy` (which ids default to native, engine gating).
- Display: `regs`, `mode`, `timing`, `edid`, `aux`, `modeset`, `modelist`, `outputs`, `flip`, `dbuf`, `vblank`, `flipdone`, `pace`.
- Memory: `ggtt`, `ppgtt`, `ppat`, `backbuf`, `flushpol`.
- Engines: `engclass` (BCS/RCS registry), `engregs`, `fwake`, `micmd`, `ring`, `lrc` (context images), `elsp`, `ereset`, `engine`, `submit`.
- Blitter: `blt`, `blit`, `blitpool`, `blitprobe`. Render: `rcspool`, `rcsparse`, `rcsbatch`, `rcsrun`.

Callers: `kernel/drv/gpu/intel/*` (boot words `intelgpu*`).
Tests: `tools/intelgpu/run.sh` (oracles + mutants), `tools/intelgpukernel/run.sh` (kernel boots).
Plan for Mesa iris/crocus: `docs/gpu/MESA-INTEL.md`.
