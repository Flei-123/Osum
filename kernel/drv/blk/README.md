# kernel/drv/blk

PCI block storage controller drivers for the OrientOS kernel.

- `nvme.fi`: NVMe PCIe controller driver (PCI D0 + MSE/Bus Master enable, CAP/MQES queue depth clamping, MSI-X -> INTx -> polling fallback, active namespace scan, 512B/4096B LBA support, command timeout reset).
- `nvmexfer.fi`: size limit of one NVMe command (MDTS) and its PRP2/PRP list; used by `nvme.fi`. Gate `tools/nvmemany`.
- `ahci.fi`, `ahci_irq.fi`, `ahci/`: AHCI SATA controller driver and MSI completion handling.

## Entry points / callers
- `kernel/block/blk.fi`, `kernel/block/nvme_class.fi`, `kernel/block/rootsel.fi`
- `kernel/fs/procnvme.fi` (`/proc/nvme` diagnostics)
- `kernel/diag/hw.fi`, `kernel/diag/hwid.fi`

## Related gates
- `tools/classes/block.sh`, `tools/nvmeinit/run.sh`, `tools/nvmemany/run.sh`, `tools/nvmetimeout/run.sh`, `tools/k2slots/run.sh`

- `nvmeapst.fi`: plans the NVMe APST table (feature 0x0C) from Identify Controller; `nvme.fi` applies it at the end of init
  (`/proc/nvme` `apst=` 0 off, 1 on, 2 unsupported, 3 `noapst`, 4 failed; `apst_ps=` target state). Gate: `tools/pcipm/run.sh`.

`nvmeoff.fi` and `ahci/ahci_off.fi` close a drive before a restart or power-off; their one caller is `block/blkoff.fi`. Gate `tools/blkoff`.
