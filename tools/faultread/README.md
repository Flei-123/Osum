# faultread

Gate for cold-start disk traffic: a mapped file paged in through `sched/proc/procfault.fi` must reach the NVMe disk as
few large commands without much over-read.

- `run.sh` builds, boots twice (control and fault run) and counts `pci_nvme_read` trace events. `KERNEL=` checks
  another kernel image, which is how the counter-check against an older kernel runs.
- `touch.c` is the guest program (static musl).

Related: `tools/nvmemany` (command size of the driver), `tools/speedcmp/coldstart` (Firefox times against Linux).
