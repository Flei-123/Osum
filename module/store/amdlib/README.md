# module/store/amdlib — shared code of the AMD iGPU probe modules

Purpose: small leaf files imported by `module/store/amdprobe.fi`, `amdpci.fi` and `amdpwr/main.fi`
(build: `tools/amdprobe/build.sh`, passed to `tools/module/build.sh` as `--libdir module/store/amdlib`).
A module may link only the `k_*` API, so everything here uses wrapping arithmetic and raw stores (see `kline.fi`).

| file | job |
|---|---|
| `kline.fi` | klog line builder (one `k_puts` per line, fixed-width hex) |
| `mmio.fi` | bounds-checked dword access to the register BAR |
| `igpu.fi` | maps BAR5 of the bound iGPU, refuses ids outside the Renoir family |
| `smuregs.fi` | register indexes and SMU message ids with their Linux source lines |
| `smuwire.fi` | mailbox transport: passive layout check, bounded waits |
| `smuquery.fi` | allow-list of the read-only messages (used by `amdprobe`) |
| `smucmd.fi` | allow-list of the power messages + step logging (used by `amdpwr`) |
| `smustat.fi`, `pcisnap.fi` | passive state lines (mailbox, GFXOFF, temperature) and PCI config lines |

Tests: gate `amdprobe` (`tools/amdprobe/run.sh`). Background: `docs/gpu/AMD-RENOIR-POWER.md`.
