# ahcirecover

Gate for the AHCI command timeout (`CMD_US` in `kernel/drv/blk/ahci/ahci_defs.fi`, 30 s like the Linux SCSI disk timeout) and the port restart log line from `ahci_recover.fi`.

- Entry point: `/root/jarvis/bin/heavy bash tools/ahcirecover/run.sh` (needs the Alpine workdir `/root/fxhp`, see `tools/linuxapps/run.sh`).
- Boots the guest on an AHCI disk and throttles the disk to 1 B/s via the QEMU monitor: 15 s (must NOT restart the port) and 40 s (must log `ahci: command failed, restarting port`).
- `OLDK=<kernel>`: counter-probe with a kernel built with the old 10 s timeout; it must restart the port after 15 s.
- `KERNEL=<img>` skips the kernel build, `KEEP=1` keeps the run directory under `/var/tmp`.
- Related gates: `ahcistall`, `ahcilock`, `ahciirq`, `ahci`.
