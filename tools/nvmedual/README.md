# nvmedual

Gate: dual boot install beside Windows on a QEMU NVMe disk (`-device nvme`). After `installer,now,beside` the
shared ESP must hold `EFI/<slug>/osum.mb` (byte-equal to the image), `EFI/<slug>/BOOTX64.EFI` and `\osboot.cfg`;
`EFI/Microsoft/Boot/bootmgfw.efi` and the fallback `EFI/Boot/bootx64.efi` stay byte-identical.
Counter-proof: the build before the `/dev/nvme0pN` fix and the NVMe raw write-run fix (`NVMEDUAL_OLD_REF`,
default cb923f03a) does not finish within `NVMEDUAL_OLD_WAIT_S` (default 600 s). Before the write-run fix every raw
sector write on NVMe carried its own FLUSH (`kernel/block/blk/blkwrite.fi`), the copy step never ended.

- Entry point: `run.sh` (registered as `nvmedual` in `tools/qa/gates.tsv`); run under `/root/jarvis/bin/heavy`.
- Reuse builds with `NEW=<dir> OLD=<dir>` (output dirs of `tools/usbimg/build.sh`).
- Disk layout: `tools/gptview/mkhp.sh` with a 256 MiB gap plus a FAT32 ESP carrying fake Windows boot files.
