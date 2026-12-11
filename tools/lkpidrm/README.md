# lkpidrm: DRM measuring ladders

Measures how far the linuxkpi shim is from compiling real DRM code, the way `tools/lkpi80211/w4.sh` does for the
Wi-Fi drivers: unpatched Linux 6.12.101 sources fetched by hash, compiled `-fsyntax-only` against the shim, three
numbers per ladder. Gate `lkpidrm` (`ladder.sh [drmcore|i915|amdgpu]`, minutes, needs the cached tarball
`/root/lkpi-src/dl612/linux-6.12.101.tar.xz`; `LKPIDRM_MEASURE=1` prints the numbers without the ratchet).

| Ladder | Units (`compat/linuxkpi/units/<name>.txt`) |
|---|---|
| `drmcore` | the helper layer compiled unmodified: dma-buf fences/resv/sync_file, xarray, idr, rbtree, list_sort, drm_mm, drm_buddy, drm_exec, drm_gpuvm, scheduler, TTM, KMS helpers, display (DP/HDMI/HDCP/DSC), hdmi.c; NOT the 11 files the kernel core replaces (GPU plan 3.2) |
| `i915` | Gen9.5 KBL (8086:5916): every i915 unit except selftests, mocks and gvt |
| `amdgpu` | Renoir/Barcelo (1002:15e7, GC 9.3, SDMA 4.1, PSP 12, SMU 12, DCN 2.1): amdgpu, pm, display minus other ASIC generations |

The lists come from `mkunits.py <fetched tree> compat/linuxkpi/units` (rules at the top of the script); regenerate
after a tree pin bump and review the diff. Row `drmtree` in `compat/linuxkpi/sources.tsv` pins the whole subset
(include, arch/x86/include, drivers/gpu/drm, drivers/dma-buf, hdmi.c, lib, kernel/locking) by one hash.

Numbers per ladder (`compat/linuxkpi/units/<name>.ratchet` holds the floor/ceiling):
- `units_ok`: units that compile. Raise `units_ok_min` when it goes up.
- `headers_missing`: headers found in neither the shim nor the DRM-family set of real headers
  (`units/drm-hdr.txt`: include/drm, uapi, dma-fence, dma-resv, ww_mutex, xarray, rbtree ...). Every other generic
  kernel header has to come from the shim, so this is the work list for new shim headers (JSON `headers_missing`).
- `undefined`: symbols the compiling units need that neither they nor the DRM shim define (`undefined_by` names
  the unit): the work list for shim functions. Counted over the compiling units only, so it can rise when units_ok rises.

`headers_missing_max` and `units_ok_min` are the one-way ratchets; `undefined_max` follows `units_ok` (more compiling units need more
symbols), it is the work list for shim functions rather than a quality number. The amdgpu include directories are the union of
what its Kbuild files add (`LKPI_AMDGPU_INCLUDE_DIRS`, `compat/linuxkpi/flags.sh`).

Header search order: real DRM headers first (the shim's own `drm/` headers are bochs-only), then the shim, then
user-ABI headers from the tree. Nothing in the tree is patched; a header the shim lacks is a measured gap, never a silent fallback.
