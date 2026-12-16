# tools/lkpipci

Gate `lkpipci`: host test (seconds, no QEMU) of the shared linuxkpi PCI runtime that the Wi-Fi module set and the
DRM modules link (`compat/linuxkpi/shim/src/pci_dev.c`, `pci_power.c`, `pci_link.c`).

- `run.sh` builds `compat/linuxkpi/hosttest/pci_harness.c` against a fake config space (PM + PCIe capability) and
  checks D-states with the 10 ms D3hot delay, PME enable, saved state order, presence, pending transactions and
  link speed/width/bandwidth/ASPM; then one mutant per rule must turn the harness red.
- Run: `bash tools/lkpipci/run.sh` (prints `LKPIPCI: <n> passed, <m> failed`).
