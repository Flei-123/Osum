# lib/gpu/intel

Native Intel GPU library (Gen9 flip/blit/render, Gen11/12 display flip): pure register/command logic with MMIO passed in as
function pointers, so the same code runs in the kernel and in host oracles.

- Generations: `ids` + `idsgen12` (PCI id to generation), `dispmap` (per-generation transcoder/pipe/plane/cursor registers, selected at probe), `scanout` (plane control sanity), `nativepolicy` (which ids default to native, engine gating).
- Display: `regs`, `mode`, `timing`, `edid`, `aux`, `modeset`, `modelist`, `outputs`, `flip`, `dbuf`, `vblank`, `flipdone`, `pace`, `hwcursor` (64x64 ARGB32 hardware cursor plane), `curddb` (Gen11+ cursor DDB range carved from plane 1 plus level 0 watermark, port of the i915 rules; pure planner), `fallback` (dead-MMIO and timeout fallback policy).
- Memory: `ggtt`, `ppgtt`, `ppat`, `backbuf`, `flushpol`.
- Engines: `engclass` (BCS/RCS registry, `bcs12` = Tiger Lake), `engregs`, `fwake`, `micmd`, `ring`, `lrc` (Gen9 and Gen12 context images, descriptors), `elsp` (ELSP for Gen9, submit queue + status page for Gen11+), `ereset`, `engine`, `submit`, `ppgtt4` (PML4/PDP top levels for the Gen12 64-bit space, `docs/INTEL-GPU.md` section 19).
- Blitter: `blt`, `blit` (incl. `hang_probe`), `blitpool`, `blitprobe`, `enginehealth` (strike policy: when a draw engine is switched off). Render: `rcspool`, `rcsparse`, `rcsbatch`, `rcsrun`; the Tiger Lake render context image is `lrc.init_rcs12` with `engclass.rcs12` (host model only, `docs/INTEL-GPU.md` section 20).

Callers: `kernel/drv/gpu/intel/*` (boot words `intelgpu*`).
Tests: `tools/intelgpu/run.sh` (oracles + mutants), `tools/intelgpukernel/run.sh` (kernel boots).
Plan for Mesa iris/crocus: `docs/gpu/MESA-INTEL.md`.

- `rc6.fi`: Gen11/Gen12 GT RC6 enable sequence (Linux `gen11_enable_rc6`) plus the register/value allow-list used by
  `kernel/drv/gpu/intel/mmio.fi`. Oracle: `tools/intelgpu/rc6.fi`.
- `engidle.fi`: engine register blocks per generation (video blocks moved from 0x12000/0x1A000 to 0x1C0000/0x1C8000 on Gen11+) and the `RING_MI_MODE` idle-bit decoding behind the sampled engine counters. Oracle: `tools/intelgpu/engidle.fi`.
- `cohprobe.fi`: the copy-engine cache coherence probe E2a (`docs/INTEL-GPU.md` 19.7): write/read tests and timings with every memory operation injected (`Ops`), so the kernel runs it against the engine and the host gate against a cache model; `pick_wb_attr` chooses the write-back PAT index from the Gen12 PAT registers, `verdict` the view the compositor may use. Oracle: `tools/intelgpu/cohprobe.fi`.
- `comppolicy.fi`: which compositor rectangles go to the copy engine (threshold, screen bounds, band, disjoint copies) and which view (uncached with flushes, or write-back) is allowed. Oracle: `tools/intelgpu/comppolicy.fi`.
- `rcspool12.fi`: Tiger Lake render engine pool layout, the no-op + store proof batch, the ring commands that start a batch (`start_ring`, GGTT or PPGTT address) and the render-domain write allow-list (`docs/INTEL-GPU.md` 20.1 and 20.2). Driven by `kernel/drv/gpu/intel/igrcs.fi` behind the word `intelgpurcs`. Oracles: `tools/intelgpu/rcspool12.fi`, `tools/intelgpu/rcsflow12.fi`.
- `mocs12.fi`: Tiger Lake (Gen12.0) global MOCS (`0x4000`, 64 entries) and L3CC (`0xb020`, 32 pairs) tables from Linux `intel_mocs.c`, MMIO write allow-list, dual-forcewake programmer (GT + render wells), and 7-bit MOCS field shift (`idx << 1`). Oracle: `tools/intelgpu/mocs12.fi`.
- `pipe12.fi`: Gen12 `PIPE_CONTROL` (6 dwords, `0x7a000004`) render flush (with HDC flush and `Wa_1409600907` depth stall), cache invalidation, and 8-byte-aligned GGTT post-sync qword write; used by `submit.fi` as the Gen12 RCS fence. Oracle: `tools/intelgpu/pipe12.fi`.
- `rcseu12.fi`, `rcsparse12.fi`, `rcs3d12.fi`: frozen Tiger Lake EU pixel shaders (`ps_solid.tgl`, `ps_blend.tgl`), Gen12 command-stream validator with exact `packets12.tsv` lengths (client vs kernel mode), and 8-page PPGTT 3D rectangle proof (solid red + alpha-blended cyan `RECTLIST` into a 64x64 linear `B8G8R8A8_UNORM` target with 4-point pixel readback). Oracles: `tools/intelgpu/rcsparse12.fi`, `tools/intelgpu/rcs3d12.fi`.
- `rcsstats12.fi`: offsets of the render pipeline statistics counters, plus the raw state and PPGTT fault registers (L3ALLOC, GT_MODE, CACHE_MODE, chicken registers, FF_MODE2, fault regs) read around the E4d batch (`docs/INTEL-GPU.md` 20.5, 20.6); `delta` is wrap safe and keeps raw registers as read. Gate `intelgpu` (`rcs3d12` oracle).
- `rcs3dvar12.fi`: E4d experiment flags (unorm path bit, no BT pool, header kernel, render-cache read/write mode, workaround prelude `rcspool12.start_ring_3d_wa`) that patch the arena of `rcs3d12.prepare_arena`; `igrcs.fi` replays the batch once per flag when the first run drew nothing (`docs/INTEL-GPU.md` 20.6). Oracle: `tools/intelgpu/rcs3dvar12.fi`.
- `dmc.fi`: Tiger Lake display DMC firmware container parser (CSS + package v1/v2 + DMC header v3, MAIN program only), loader (event handlers off, program RAM at the header start address, MMIO pairs, `DC_STATE_DEBUG`, read-back check), `allow_dc` (`DC_STATE_EN` = DC6) and the register allow-list. Oracle: `tools/intelgpu/dmc.fi`. Driven by `kernel/drv/gpu/intel/igdmc.fi` behind the word `intelgpudc` (`docs/INTEL-GPU.md` 22).
- `psr.fi`: source PSR enable state of the scanned-out transcoder plus the eDP sink PSR capability decoding (DPCD 0x70..). Oracle: `tools/intelgpu/psrcaps.fi`; reader `igpsr.fi` behind `intelgpupsr` (read only).
- `psrenable.fi`: PSR1 enable/release on Tiger Lake in the order of i915 `intel_psr.c` (VSC SDP header, sink enable DPCD 0x170, `EDP_PSR_DEBUG` mask, `EDP_PSR_CTL`), state/frame counter readers, MMIO write guard. Oracle `tools/intelgpu/psrenable.fi`; driver `igpsr.fi` behind `intelgpupsron`.
- `pwwell.fi`: display power wells PW2..PW5 on Tiger Lake: drops the driver requests (highest first, PW1 stays) so the DMC can enter DC5/DC6, write guard `write_ok`; oracle `tools/intelgpu/pwwell.fi`.
