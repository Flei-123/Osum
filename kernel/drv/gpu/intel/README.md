# kernel/drv/gpu/intel

Kernel side of the native Intel display driver (MMIO is write-allowlisted in `mmio.fi`).

- `probe.fi`: PCI bind, generation, display map selection, boot-word and default policy (`intelgpuoff` always wins).
- `igflip.fi` / `igback.fi`: double buffer and fb hook; refuses unless the firmware plane is linear XRGB8888 and the front buffer is proven through GGTT readback.
- `igcurddb.fi`: cursor buffer allocation (default on TGL since 17.12., `intelgpuddb` forces it elsewhere) when the firmware left `CUR_BUF_CFG` at 0 (Surface): shrinks plane 1, re-arms it, waits two frames, then writes the cursor range and level 0; restores the firmware ranges on any mismatch (`cursor_alloc=`, `cursor_plan=`, `cursor_wm=` in `/proc/intelgpu`). Gate: `tools/intelgpu/surface.fi` on the real register image.
- `igcursor.fi`: 64x64 ARGB32 hardware cursor plane (`CUR_CTL`/`CUR_BASE`/`CUR_POS`, wired to WM and `/proc/gpu` `hw_cursor`); falls back cleanly to software cursor on error or `nohwcur`.
- `igfallback.fi`: automatic GOP framebuffer fallback state and reason reporting (`fallback_reason=...` in `/proc/intelgpu`) on `0xFFFFFFFF` MMIO reads or flip/vblank timeouts.
- `igmode.fi`, `igvblank.fi`, `igblit.fi`, `igppgtt.fi`, `view.fi` (`/proc/intelgpu`): same-mode apply (gen 9 only), frame counter, blitter (gen 9 engines only), status and diagnostics (`gen`, `pci_id`, `pipe`, `plane_ctl`, `flip_status`, `hw_cursor`, `vblank_count`, `fallback_reason`).
- Gen 11/12 (ids in `lib/gpu/intel/idsgen12.fi`): display flip + hardware cursor; no engines, no EDID/AUX unless `intelgpuedid` is set.

Defaults: `lib/gpu/intel/nativepolicy.fi` lists the generations proven on silicon (display: Gen9 + TGL, engines: TGL, cursor carve-out: TGL), not single PCI ids. Opt in with `intelgpuback`, force the UEFI framebuffer with `intelgpuoff`.
Tests: `tools/intelgpu/run.sh` (host oracles), `tools/intelgpukernel/run.sh` (QEMU boots, no Intel GPU there).

Hang protection and diagnosis (HP 8086:5916 `intelgpuback` hang, 9.12.2026):
- `mmio.us` waits through `lib/gpu/intel/spin.fi`: a stalled time source ends the wait after a spin cap instead of looping forever (`mmio.clock_stalls()`). Oracle `tools/intelgpu/spin.fi`.
- `igcrumb.fi` records the step about to run (`lib/gpu/intel/steps.fi`: bind, edid, vblank, flip alloc/copy/ggtt, cursor, blit, mode, attach, first present, running) in the CMOS phase byte (`diag/safe.fi`, only with `safeauto`) and as a klog line. After a hang plus hard reset `/proc/safe` shows `crumb=<step>` of the previous boot.
- A boot that never reached "good" makes the next boot a safe boot; `diag/safe.fi` now strips `intelgpu*` words there, so one hard reset is enough to get back to a working GPU path.

GGTT, front buffer and cursor guards (r1345):
- Every batch of GGTT PTE writes (`dbuf.setup` in `igflip.stage`, cursor in `igcursor.stage`, blit pool in `igblit.stage`, `igprobe.remap`) is followed by `ggtt.invalidate(rd, wr, gen)`: `GFX_FLSH_CNTL` (0x101008) plus posting read on Gen9 SKL/KBL only, skipped on Gen11+ like i915 (`needs_wc_ggtt_mapping`). A permitted PTE range also permits the flush write in `mmio.fi`.
- `igflip.stage` refuses a striped front buffer (`fb.stripe`, `flip_status=2`): only one window of it is mapped, `copy_front` would read past it.
- `igcursor.stage` reads `CUR_BUF_CFG` (0x7017c + pipe stride) and keeps the software cursor when the firmware assigned no DDB blocks and `igcurddb` did not allocate one (`cursor_status=6`, raw value in `cursor_ddb=`).
- Present waits are bounded: `flip.wait_live` polls 40 x 1 ms, a timeout rolls back, 3 misses fall back to GOP. `back_alias=` shows why the back buffer is or is not a WC alias (0 unused, 1 active, 2 front not WC, 3 no 2 MiB run, 4 no window).
- Source-order guards and counter-proofs: `tools/intelgpu/kernel_order.py` (run by `tools/intelgpu/run.sh`).

Scanout proof (`igscan.fi`, shown in `/proc/intelgpu`): the bridge screenshot reads the WM buffer, not the panel, so these values come from the display hardware.
- `scan_surf`: live `PLANE_SURF`; `scan_page`: 0 none, 1 front, 2 back, 3 foreign page; `draw_surf`: page the WM draws into next.
- `scan_colors`: distinct colours (max 16) of an 8x8 grid read back from the scanned page; boot log text is about 2, a presented desktop many.
- `gfx/fb/fbextwatch.fi` falls back to GOP when a painted frame is not followed by a flip for 2 s (also after the first flip). Gate: `tools/ramback/run.sh`.

- `igrc6.fi`: runs `gpu.intel.rc6` once after the driver bound (only when the intelgpu driver is wanted; boot word `norc6`
  skips it). `/proc/intelgpu`: `rc6=` (0 not run, 1 ok, 2 forcewake, 3 verify, 4 gen), `rc6_residency=`.
- `igblit.fi` (boot word `intelgpublit`): Gen9 (ELSP) and Tiger Lake (ELSQ, 4-level PPGTT built by `igppgtt.fi`) blitter bring-up with a pixel self-test; `/proc/intelgpu` `blit_*`, `ppgtt_*`, fault registers per generation. Default on only for ids in `nativepolicy.PROVEN_ENGINE_DEVICES` (Tiger Lake `9a49`) under the `safeauto` crash net; the word runs the full trial (marks held on screen, on Gen12 one deliberate hang: `hang_test`, `hang_cycles`, `blit_strikes`). Callers use `fill_rect`/`copy_rect` and fall back to the CPU (`fill_or_cpu`) on any result other than `S_OK`; `enginehealth` switches the engine off (`S_DISABLED`) after a second hang (`docs/INTEL-GPU.md` section 19.3).
- `igspin.fi`: writes the spinner batch into the last page of the back buffer for the deliberate hang and puts the 16 bytes back afterwards.
- `igrcs.fi` (word `intelgpurcs`, never a default, Gen12 only): Tiger Lake render engine (RCS0) bring-up behind the copy engine's stage: an 18-page pool behind the cursor pages (`igflip.rcs_pool_ggtt_offset`), the shared 4-level page tables, Tiger Lake MOCS programming (`mocs12.program`, `mmio.permit_render` opens both `rcspool12` and `mocs12` allow-lists), `PIPE_CONTROL` post-sync ring fence and batch store (`rcs_pipe_magic`), a magic store, one deliberate hang with render-domain reset, and an E4d 3D pipeline proof (`rcs3d12` validated by `rcsparse12`) drawing solid red + alpha-blended cyan rectangles into a 64x64 PPGTT target with 4-point readback (`rcs_3d_status`, `rcs_px_*`). `run_ring` is the entry for later render callers: anything but `engine.S_OK` means the caller draws on the CPU; two hangs switch the engine off for the boot. `viewrcs.fi` prints `rcs_*` in `/proc/intelgpu` (`docs/INTEL-GPU.md` 20.2). Gates: `tools/intelgpu/rcsflow12.fi` (hardware model), `tools/intelgpu/kernel_order.py` (source order), `tools/intelgpukernel/run.sh` (QEMU boots with the word, no GPU there).
- `igengine.fi`: read-only sampler of the four engines' `RING_MI_MODE` idle bit (16 reads, 20 us apart, per `/proc/gpu` read); cumulative counters `gpu0.eng_*`, decoding in `lib/gpu/intel/engidle.fi`.

Coherence probe and compositor hook (`docs/INTEL-GPU.md` 19.7, all default off):
- `igcoh.fi` (word `intelgpucoh`, also run by `intelgpucompwb`): maps a scratch surface twice (uncached and write-back view, `igppgtt.map_region`) and runs `gpu.intel.cohprobe`; `viewcoh.fi` prints `coh_*` in `/proc/intelgpu`.
- `igcomp.fi` (words `intelgpucomp`, `intelgpucompwb`): attaches `fill_hook`/`copy_hook` to `fb.accel_attach`; large rectangles go to the copy engine (`igblit.fill_surface`/`copy_surfaces`), everything else and every engine refusal stays on the CPU loops. `viewcomp.fi` prints `comp_*` in `/proc/intelgpu`, `fs/procfs/pfgpu.fi` the `gpu0.comp_eng_*` lines.
- `igcompsw.fi` (test word `intelgpucompsw`): software accelerator and the pixel-equality self-test behind gate `tools/intelgpucomp`.
- `igppgtt.fi` keeps a 36-page table pool, `next_view_va` hands out 2 MiB aligned address space behind the back buffer for second views, `allow_region` tells the audit about them.
- `igalias.fi` reports why the WC alias of the back buffer does not fit (`back_alias_wanted/front/room`, `docs/INTEL-GPU.md` 19.8).
- `igrcsdiag.fi`: E4d diagnostics for `igrcs.fi` (pipeline counters before/after the 3D batch with the render well held, pixel census of the render target, ACTHD/IPEHR/EIR after the batch); printed by `viewrcs.fi` as `rcs_st_*`, `rcs_px_changed`, `rcs_3d_*` (`docs/INTEL-GPU.md` 20.5).
- `igdmc.fi`: boot word `intelgpudc` (Tiger Lake only): reads `/lib/firmware/i915/tgl_dmc_ver2_12.bin`, loads the DMC (lib `gpu.intel.dmc`) and allows DC5/DC6; result `dmc=` plus `dmc_version=`, `dc_state=`, `dc5_count=`, `dc6_count=` in /proc/intelgpu. The firmware is staged by `tools/usbimg/dmcfw.sh` (OTA via `tools/ota/stage-firmware.sh`).
- `igpsr.fi`: boot word `intelgpupsr`: reads the eDP sink PSR capabilities over DP-AUX (read only), `psr_sink=`, `psr_caps=`, `psr_setup_us=`, `psr_source=` in /proc/intelgpu. Boot word `intelgpupsron` (Tiger Lake, needs the back buffer) additionally enables PSR1 after `ENGAGE_AFTER_PRESENTS` presents (`igback.present` calls `engage`; `igback.leave` calls `release` before the framebuffer is written directly again); `psr_engage=`, `psr_on=`, `psr_state=`, `psr_frames=` (raw perf counter, about 1000/s in self refresh, not a frame rate), `psr_release=`. Only plane flips and cursor register writes may change the picture while PSR is on (lib `gpu.intel.psrenable`). Every direct front-buffer writer (panic picture in `gfx.panikbild`, `/dev/fb` writes in `fbdraw.write_bytes`, the suspend pattern in `schlaf`) first calls `fb.front_write_notice`, which reaches `igback.hook` (`fb.EXT_FRONT_WRITE`) and releases PSR; gate: `tools/intelgpu/kernel_order.py`.
