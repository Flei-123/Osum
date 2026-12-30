# lkpidrm: DRM measuring ladders

Measures how far the linuxkpi shim is from compiling real DRM code, the way `tools/lkpi80211/w4.sh` does for the
Wi-Fi drivers: unpatched Linux 6.12.101 sources fetched by hash, compiled `-fsyntax-only` against the shim, three
numbers per ladder. Gate `lkpidrm` (`ladder.sh [drmcore|i915|amdgpu]`, minutes, needs the cached tarball
`/root/lkpi-src/dl612/linux-6.12.101.tar.xz`; `LKPIDRM_MEASURE=1` prints the numbers without the ratchet).

| Ladder | Units (`compat/linuxkpi/units/<name>.txt`) |
|---|---|
| `drmcore` | the helper layer compiled unmodified: dma-buf fences/resv/sync_file, xarray, idr, rbtree, list_sort, drm_mm, buddy (`drivers/gpu/buddy.c`), drm_exec, drm_gpuvm, scheduler, TTM, KMS helpers, display (DP/HDMI/HDCP/DSC), hdmi.c; NOT the DRM core files, which are part of the shim runtime (`LKPI_DRM_CORE_NAMES`, GPU plan 3.2) |
| `i915` | the whole i915 driver of the pinned tree for every chip generation (gen2 to Xe_LPD+, display, GT, GuC/HuC, PXP, GVT-g) except `units/exceptions.txt` |
| `amdgpu` | the whole amdgpu module for every ASIC (SI to RDNA3/4, GC/SDMA/PSP/SMU/DCN of all generations, display, power, KFD, ACP) except `units/exceptions.txt` |

Boss decision 11.12.2026: i915 and amdgpu must run on any Intel/AMD hardware later, so the lists are NOT filtered by our test
machines (HP KBL, Lenovo Renoir); those are only the first run tests. The only exclusions are KUnit/selftests and pure debug
units (debugfs, tracepoint instantiation), each with its reason in `units/exceptions.txt`; `units/<ladder>.excluded` lists
what that leaves out. The target of the metric is 100 % of the list. Gate `lkpidrm` checks that the lists equal what
`mkunits.py` derives, so they cannot shrink silently. Not covered (separate drivers, own ladders later): `radeon`, `xe`.

The lists come from `mkunits.py <fetched tree> compat/linuxkpi/units` (rules at the top of the script); regenerate
after a tree pin bump and review the diff. Row `drmtree` in `compat/linuxkpi/sources.tsv` pins the whole subset
(include, arch/x86/include, drivers/gpu/drm, drivers/dma-buf, hdmi.c, buddy.c, lib, kernel/locking, and
`drivers/platform/x86/intel_ips.h`, the one header outside the DRM tree that `i915/gt/intel_rps.c` includes, and `drivers/i2c/algos/i2c-algo-bit.c`, the bit-banging I2C algorithm of the DDC channels) by one hash.

Numbers per ladder (`compat/linuxkpi/units/<name>.ratchet` holds the floor/ceiling):
- `units_ok`: units that compile. Raise `units_ok_min` when it goes up.
- `headers_missing`: headers found in neither the shim nor the DRM-family set of real headers
  (`units/drm-hdr.txt`: include/drm, uapi, dma-fence, dma-resv, ww_mutex, xarray, rbtree ...). Every other generic
  kernel header has to come from the shim, so this is the work list for new shim headers (JSON `headers_missing`).
- `undefined`: symbols the compiling units need that neither they nor the DRM shim define (`undefined_by` names
  the unit): the work list for shim functions. The shim here is the DRM base (`LKPI_DRM_BASE_SOURCES`), the DRM runtime
  `compat/linuxkpi/shim/drmrt` (`LKPI_DRM_RT_UNITS`) and the unmodified Linux DRM core (`LKPI_DRM_CORE_NAMES`). Symbols a ladder gets from another
  ladder's units (`dma_fence_release`, `drm_printf`, `rb_next`, ...) still count as undefined for it: the three lists are
  measured separately, so a symbol is only gone from the work list when the shim or its own units define it. Counted over the compiling units only, so it can rise when units_ok rises.

`headers_missing_max` and `units_ok_min` are the one-way ratchets; `undefined_max` follows `units_ok` (more compiling units need more
symbols), it is the work list for shim functions rather than a quality number. The amdgpu include directories are the union of
what its Kbuild files add (`LKPI_AMDGPU_INCLUDE_DIRS`, `compat/linuxkpi/flags.sh`).

Renoir bring-up stages (Lenovo 21DL, `renoir-stages.tsv`): `undefgroups.py <amdgpu.json> --stages renoir-stages.tsv`
groups the undefined symbols by kernel subsystem for the cumulative stages `probe` (PCI probe, discovery, VBIOS, GMC,
IH, PSP), `smu` (swsmu SMU12) and `dcn21` (display core for DCN 2.1): the shim work list in bring-up order. Without
`--stages` it groups the whole ladder. The gate checks the stage totals against `renoir_<stage>_undefined_max` in
`amdgpu.ratchet` (only falls; a new symbol in `amdgpu_device.c` must trip it, counter-proof).

## Link gate

`link.sh` (gate `lkpidrmlink`, minutes): the ladder compares symbol names per unit, the linker sees the whole set. It links every i915 unit, the
libraries (`units/drmbase.libs`), the Linux DRM core, the shim and both module entries into one image: 0 undefined, 0 defined twice, every Linux
initcall called by a module entry, no DRM structure or `drm/` header of our own in the shim. Counter-proofs: a dropped initcall, a missing runtime
unit, a second `drm_gem_object_init`, a `drm_device` in the shim. `LKPI_LINK_KEEP=<dir>` keeps the objects. `compat/linuxkpi/drmobjs.sh` has the one
set of compile functions that the ladders, this gate, `drmlib` and the module builds share.

## Load gate

`load.sh` (gate `lkpii915load`, QEMU + host harness): the unmodified i915 as a signed store package. QEMU has no Intel GPU, so the package is built with a
test id (`LKPI_TEST_PCI_ID`, `compat/linuxkpi/build.sh`) and the `edu` device stands in for a Kaby Lake. Checked: chip identified, first register read seen in the
QEMU trace, clean way out of the failed probe, second load; on the host the whole probe (stolen memory, GGTT, KMS client) and unload. `LOAD_KEEP=<dir>` keeps the logs, `KERNEL=<file.mb>` skips the kernel build.

Header search order: real DRM headers first (the shim has no `drm/` headers), then the shim, then
user-ABI headers from the tree. Nothing in the tree is patched; a header the shim lacks is a measured gap, never a silent fallback.

## Dev loop (a minute per round instead of a full run)

`ladder.sh` takes minutes per ladder. To work off the failing units use the first compiler error of every unit:

    heavy bash tools/lkpidrm/firsterr.sh i915 out1.tsv                 # all units of the ladder, first error each
    python3 -I tools/lkpidrm/errhist.py out1.tsv 30                    # biggest shim gaps first (units per message)
    heavy bash tools/lkpidrm/firsterr.sh i915 out2.tsv out1.tsv        # only the units that still failed in out1.tsv

`LKPI_TREE=/root/lkpi-src/tree612/linux-6.12.101` skips the fetch. The numbers that count stay those of `ladder.sh`.

Rules that came out of closing the gaps (6.12.101 headers are the model, never invent a layout):
- A shim header has to work in every build that includes it: the shim's own sources, the Wi-Fi drivers and bochs see only the
  shim include directory. User-ABI headers of the tree (`linux/fcntl.h`, `asm-generic/*`, `uapi/*`) and real DRM-family headers
  exist only in the DRM ladders, so a shim header includes them behind `#if __has_include(...)`.
- A macro the shim lacks does not report "undefined macro": the use parses as a function call and shows up as
  `expected ')' before string constant`, `'<label>' undeclared`, `'<member>' undeclared` or `invalid use of void expression`.
  Search the shim for the macro name before looking at the driver (e.g. `unsafe_put_user`, `hash_for_each_safe`,
  `DEFINE_SHOW_STORE_ATTRIBUTE`, `BIN_ATTR`, `SENSOR_DEVICE_ATTR`).
- A CONFIG_ option that selects a prototype or a stub in a driver header (`CONFIG_PERF_EVENTS`, `CONFIG_COMPAT`,
  `CONFIG_VGA_SWITCHEROO`, `CONFIG_DRM_I915_DP_TUNNEL`) belongs in `shim/include/osum/kconfig_drm.h`: without it the driver
  file redefines the stub of its own header.
- A self-contained data-structure header of the tree (`linux/hwmon.h`) is better pinned in `units/drm-hdr.txt` than copied.
- Long tables of constants or layouts (sound rates, `migrate_vma`, `mmu_notifier_range`, PCI bus speeds, the PM events) are extracted from the
  fetched tree by a script with the comments stripped, not typed: a shim copy cannot drift from 6.12 that way. Header lines of
  `units/drm-hdr.txt` under `arch/x86/include/` are staged as `<asm/...>` (the real `asm/intel-family.h` needs the `VFM_MAKE` packing of the
  shim's `asm/cpu_device_id.h`).
- A pinned real header replaces the shim header of the same name in the DRM ladders only (`first` comes before the shim); the shim
  keeps its own version for the Wi-Fi drivers and bochs. When the real one pulls a header the shim lacks (`linux/cpumask_types.h`,
  `linux/dmaengine.h`, `asm/video.h`), add a small shim header in the Linux layout rather than dropping the pin.
- A dead file of the pinned tree (no Makefile builds it, its header is absent) goes into `units/exceptions.txt` with that reason;
  check `grep <name> <dir>/Makefile` first. Four exist so far (vcn_v5_0_1, dml2_core_shared, link_hwss_hpo_frl, dc/dce/dce_clk_mgr).

`leak.sh` (gate `lkpii915leak`, host only): 1000 client lifetimes on i915 with a fake GPU leave the module heap unchanged; counter-proof with a shim that keeps closed files.
