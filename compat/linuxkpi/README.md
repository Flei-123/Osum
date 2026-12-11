# linuxkpi

Linux driver compatibility layer: unmodified Linux 6.12.101 drivers and libraries (hash-pinned in `sources.tsv`,
fetched by `fetch.sh`, never patched in the repo) run on a small C shim and load as signed store modules.

- `shim/`: headers (`include/`), runtime (`src/`), DRM-library runtime (`drmrt/`: ww_mutex, rcu, kv*, bitmap, irq_work; README there), per-driver glue (`driver/`). Wi-Fi: `src/wifi_*.c`; DRM:
  `src/drm_*.c` (bochs KMS), `src/drm_gem_bridge.c` (GEM over the generic GPU core), `src/drm_gc_kernel.c` (that core through the module ABI).
- `units/`: pinned unit lists and ratchets of the measuring ladders; `treeprobe.{sh,py}` measures, `flags.sh` has the
  compile flags per driver. Gates: `lkpi80211w4`, `lkpirtw89` (Wi-Fi, `tools/lkpi80211`), `lkpidrm` (`tools/lkpidrm`).
- `hosttest/`, `gembridge/`, `drmlib/`: freestanding host tests (no QEMU), see the READMEs there. Gates `linuxkpi`
  (via `hostbuild.sh`), `gembridge`, `drmlib`.
- `*.sh` at this level: package and module builds (`wifimod.sh`, `rtwmod.sh`, `pack.sh`, ...), `gate.sh` closure check.
- Plan: `docs/LINUXKPI-PLAN.md`, GPU part `docs/GPU-PLAN.md` sections 3.2 and 5.
