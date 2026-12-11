# tools/pwrprobe — measure SoC power on a live AMD Zen machine without a reflash

Purpose: a signed ring-0 module (`module/store/pwrprobe.fi`) prints raw Zen energy counters,
P-state table, HWCR and C-state config to klog; `report.py` turns the lines into watts.
Used on the Lenovo 21DL (Ryzen 7 5825U) to separate "the package burns power" from "something
outside the RAPL domain does".

## Entry points
- `build.sh <outdir> [match]` — builds the release-signed package `<outdir>/pwrprobe/` (default match: `pci 1022:1630`).
- On the device (full paths, no pipes): put the three files on the server under `/srv/store/belege/<dir>/pwrprobe/`,
  then `/bin/mkdir /tmp/pp /tmp/pp/pwrprobe`, `/bin/fetch -o /tmp/pp/pwrprobe/<file> https://store.fleitec.com/belege/<dir>/pwrprobe/<file>`
  for `driver.inf`, `driver.inf.sig`, `pwrprobe.omod`, then `/bin/drvctl install /tmp/pp/pwrprobe` and `/bin/drvctl load pwrprobe`.
  Every further sample: `/bin/drvctl unload pwrprobe`, `/bin/drvctl load pwrprobe`. Read with `/bin/grep pwrprobe /proc/klog`.
  A changed module needs `drvctl remove pwrprobe` + install from a NEW directory (fetch refuses to overwrite).
- `report.py <klog.txt> --tsc-hz N` — N = `tsc_hz=` of `/proc/cpus`. Prints package watts per interval, the busy-core
  calibration (one load spins one core ~3 s), decoded P-states, boost flag, CC6 enable bits.

## Pitfalls
- `k_dec` reaches only the serial port; klog gets `k_puts` lines cut at about 88 characters, so three values per line.
- A checked add, an indexed array store or an unproven `as u8` cast links `osum_panic`, which a module cannot resolve.
  Use `+%`, `-%`, raw `__mmio_write8` and masks. The gate checks the symbol list.
- Core energy (`core`) belongs to whichever core ran the load; only compare it inside one load (S vs T line).
- Not reachable from a module (tried on the 21DL, 11.12.2026): the SMN window (`k_pcicfg_*` at 0x60/0x64 reads all-ones) and the Intel thermal MSRs
  0x19C/0x1A2 (#GP; modguard recovers, klog shows `fault vec,offset: 0xd`, and the package stays banned until `drvctl remove pwrprobe`).

## Tests
Gate `pwrprobe` (`run.sh`, host only): build + symbol check, mutant with a checked add, report numbers on real klog lines
(`sample-klog.txt`, Lenovo 11.12.2026), counter wrap.
