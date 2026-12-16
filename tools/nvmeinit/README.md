# tools/nvmeinit

QEMU gate for NVMe controller initialization resilience, `/proc/nvme` diagnostics, and `/proc/partitions` isolation.

## Coverage
- Normal NVMe boot, `/proc/nvme` 16-field contract, `/proc/partitions` size.
- `nvmeclearmse`: clears PCI MSE + Bus Master before init to prove enable-before-CAP-read.
- `nvmenomsix`: MSI-X + INTx unavailable -> polling fallback (`msix=0`, `poll=1`).
- `nvmesmallmqes`: small controller MQES=16 (< 64) -> `qdepth` clamped to 16 with full wrap-around I/O.
- Real QEMU `nsid=2` active namespace discovery (`ns_scan` before `identify`).
- Real QEMU 4096-byte logical block size (`lbads=12`).
- `nvmebadcap`: CAP read failure -> English klog with step + register value, `/proc/nvme` `fail_step=cap`, no phantom `nvme0` / `ram0` size leak in `/proc/partitions`.
- No NVMe device attached -> `/proc/nvme` `present=0 ready=0`, no `nvme0` in `/proc/partitions`.

## Run
```bash
/root/jarvis/bin/heavy bash tools/nvmeinit/run.sh
```
