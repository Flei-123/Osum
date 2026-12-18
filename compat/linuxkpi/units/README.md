# units

Pinned unit lists and ratchets of the measuring ladders (method: `tools/lkpi80211/w4.sh`, `tools/lkpidrm/README.md`).

- `<driver>.txt`: the Linux source files of a ladder, relative to the fetched tree (hash-pinned in `../sources.tsv`).
- `<driver>.ratchet`: `units_ok_min`, `headers_missing_max`, `undefined_max` as measured; a change must move them in
  the good direction in the same commit. `iwlwifi`, `rtw89`: Wi-Fi (gates `lkpi80211w4`, `lkpirtw89`);
  `drmcore`, `i915`, `amdgpu`: DRM (gate `lkpidrm`, `undefined` counted over the compiling units only).
- `<driver>.libs` (amdgpu): Linux library units the module links in a real kernel (TTM, drm_sched, dma-fence/resv, drm_mm,
  buddy, suballoc, drm_exec, rbtree/xarray/interval_tree); treeprobe measures them like driver units, so their definitions
  only count together with their own undefined symbols (renoir probe stage includes them, `tools/lkpidrm/renoir-stages.tsv`).
- `i915.libs`: the library units i915 links through its Kconfig selects (KMS helper, display DP/HDMI/HDCP/DSC helpers, TTM, buddy, dma-fence/resv, sync_file, xarray/idr/rbtree, interval tree); the subset of `drmcore.txt` without the scheduler, gpuvm, exec, shmem/dma/vram GEM helpers (i915 has its own).
- `rtw89.match`: PCI ids the rtw89 package binds.
- `drm-hdr.txt`: real headers of the pinned tree the DRM ladders and gate `drmlib` put in front of (`first`) or behind
  (`last`) the shim include directory.
- `exceptions.txt`, `<ladder>.excluded`: the justified exclusions of the driver ladders (`i915`, `amdgpu`) and the units they
  remove; everything else of the driver is a unit for every chip generation (`tools/lkpidrm/mkunits.py` derives the lists).
- `kconfig_drm.h` (shim/include/osum): the Kconfig of the DRM ladders. Subsystems Osum does not have are listed in its comment and stay UNSET (the real headers supply the CONFIG=n inlines); the units Kbuild builds only with them are in `exceptions.txt`. Gate `lkpidrm` fails when a listed subsystem is defined again.
