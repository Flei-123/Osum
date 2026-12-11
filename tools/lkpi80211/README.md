# tools/lkpi80211

Gates for the linuxkpi-802.11 shim (`compat/linuxkpi`, plan and status in `docs/LINUXKPI-80211.md`) and the Wi-Fi driver packages built on it.

| Script | Gate | What it checks |
|---|---|---|
| `run.sh` | `lkpi80211` | op planner, mac80211 object layer and shim runtime on the host (fake driver, mutants) |
| `qemu.sh` | none, run by hand | fake radio module through the shim in QEMU: scan, auth, WPA2, DHCP, ping; counter-proofs |
| `unload.sh` | `lkpiunload` | `drvctl unload` of a Wi-Fi package with a live link must not crash; counter-proof on a kernel without the fix |
| `iwl.sh`, `ax201.sh`, `w4.sh` | `lkpiiwl`, `lkpiax201`, `lkpi80211w4` | iwlwifi (AX201 / 8265) builds, pins and QEMU probes, tree probe |
| `rtw89.sh`, `rtw89-qemu.sh` | `lkpirtw89`, `lkpirtw89q` | rtw89 (RTL8852BE, Lenovo): pins, allocation sizes, closure, package, QEMU load probe |

Entry points: `tools/qa/gates.sh --only <gate> --run`. Support files: `host.fi`, `dump.fi`, `kcheck.fi`, `linkcmd.py`, `synccheck.py`, `hpab/` (host-side helpers of `run.sh`).
Scenario gates need `qemu-system-x86_64`; `LKPI_UNLOAD_*` variables of `unload.sh` are described in its header.
