# linuxkpi

Linux driver compatibility layer: unmodified Linux 6.12.101 drivers and libraries (hash-pinned in `sources.tsv`,
fetched by `fetch.sh`, never patched in the repo) run on a small C shim and load as signed store modules.

- `shim/`: headers (`include/`), runtime (`src/`), DRM-library runtime (`drmrt/`: ww_mutex, rcu, kv*, bitmap, irq_work; README there), per-driver glue (`driver/`). Wi-Fi: `src/wifi_*.c`; DRM:
  the unmodified Linux DRM core on `drmrt/`, `src/drm_gem_bridge.c` (buffers of the generic GPU core), `src/drm_gc_kernel.c` (that core through the module ABI).
  There is no DRM structure of our own; gate `lkpidrmlink` keeps it that way.
- `drmobjs.sh`: compiles and links DRM module sets (base module, driver, mutants, host harness). `build.sh <out> [bochs|fakegc|fakeuapi|i915]`:
  base module `linuxkpi` plus one driver. A render driver serves `/dev/dri` itself (`shim/drmrt/file_ops.c`, gate `drmfiles`).
- `units/`: pinned unit lists and ratchets of the measuring ladders; `treeprobe.{sh,py}` measures, `flags.sh` has the
  compile flags per driver. Gates: `lkpi80211w4`, `lkpirtw89` (Wi-Fi, `tools/lkpi80211`), `lkpidrm`, `lkpidrmlink`, `lkpii915load` (`tools/lkpidrm`).
- `hosttest/harness.c` + `fake_gc.c`: the kernel's module ABI on the host, runs the real base and driver modules.
- `hosttest/`, `gembridge/`, `drmlib/`: freestanding host tests (no QEMU), see the READMEs there. Gates `linuxkpi`
  (via `hostbuild.sh`), `gembridge`, `drmlib`.
- `*.sh` at this level: package and module builds (`wifimod.sh`, `rtwmod.sh`, `pack.sh`, ...), `gate.sh` closure check.
- Firmware: `fwpins.sh` writes the pin table (size, sha256) a module loads through `lkpi_firmware_load_pins`; `fwfetch.sh`
  fetches the blobs `fw-<driver>.txt` lists (rows of `sources.tsv`). `drmpkg.sh <i915|amdgpu>` builds `lkpi-<driver>` for every machine of
  `match-i915.txt` (8086:5916 Kaby Lake, 8086:9a49 Tiger Lake) with their DMC blobs; a new machine is one line there, one in
  `fw-i915.txt` and one in `hosttest/fake_intel.c`.
- Plan: `docs/LINUXKPI-PLAN.md`, GPU part `docs/GPU-PLAN.md` sections 3.2 and 5.
