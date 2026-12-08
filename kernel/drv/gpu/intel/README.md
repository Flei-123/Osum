# kernel/drv/gpu/intel

Kernel side of the native Intel display driver (MMIO is write-allowlisted in `mmio.fi`).

- `probe.fi`: PCI bind, generation, display map selection, boot-word and default policy (`intelgpuoff` always wins).
- `igflip.fi` / `igback.fi`: double buffer and fb hook; refuses unless the firmware plane is linear XRGB8888 and the front buffer is proven through GGTT readback.
- `igcursor.fi`: 64x64 ARGB32 hardware cursor plane (`CUR_CTL`/`CUR_BASE`/`CUR_POS`, wired to WM and `/proc/gpu` `hw_cursor`); falls back cleanly to software cursor on error or `nohwcur`.
- `igfallback.fi`: automatic GOP framebuffer fallback state and reason reporting (`fallback_reason=...` in `/proc/intelgpu`) on `0xFFFFFFFF` MMIO reads or flip/vblank timeouts.
- `igmode.fi`, `igvblank.fi`, `igblit.fi`, `igppgtt.fi`, `view.fi` (`/proc/intelgpu`): same-mode apply (gen 9 only), frame counter, blitter (gen 9 engines only), status and diagnostics (`gen`, `pci_id`, `pipe`, `plane_ctl`, `flip_status`, `hw_cursor`, `vblank_count`, `fallback_reason`).
- Gen 11/12 (ids in `lib/gpu/intel/idsgen12.fi`): display flip + hardware cursor; no engines, no EDID/AUX unless `intelgpuedid` is set.

Defaults: `lib/gpu/intel/nativepolicy.fi` lists the ids proven on silicon; empty until a real device has run the back-buffer path. Opt in with `intelgpuback`, force the UEFI framebuffer with `intelgpuoff`.
Tests: `tools/intelgpu/run.sh` (host oracles), `tools/intelgpukernel/run.sh` (QEMU boots, no Intel GPU there).
