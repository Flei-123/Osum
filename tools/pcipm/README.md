# tools/pcipm

Gate `pcipm` (`bash tools/pcipm/run.sh`, `PCIPM_IMG=<kernel>` skips the build): desktop boot on q35 with 8 cores and an NVMe
behind a PCIe root port.

- `/proc/interrupts` shows one column per core (the Surface hang report: not reproducible in QEMU, kept as a regression check).
- `/proc/pcie` reports `aspm=` / `d3hot=` (`kernel/bus/pcipm.fi`), `/proc/nvme` reports `apst=` (`kernel/drv/blk/nvmeapst.fi`).
- Counter-proofs: `noaspm` leaves every link alone, `noapst` leaves APST off (`apst=3`).
Real ASPM/APST effect (package C-states) can only be measured on the device.
