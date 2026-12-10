# otaesp

Gate: `ota system esp` on a QEMU NVMe disk (`-device nvme`) whose EFI System Partition is partition 2 and whose
partition 1 is not FAT (Surface Laptop layout). The ESP must be found through the GPT, mounted as `/dev/nvme0p2`
(`kernel/user/espname.fi`), its `osboot.cfg` read and its free space computed (`kernel/user/ota/espspace.fi`).
Counter-proof: the build before the fix only tried `/dev/nvme01` (never resolved by the kernel) and answers
`esp: none found` on the same disk, which is how every `ota system apply` on the Surface ended in
`cannot mount the ESP`.

- Entry point: `run.sh` (registered as `otaesp` in `tools/qa/gates.tsv`); run under `/root/jarvis/bin/heavy`.
- Reuse builds with `NEW=<dir> OLD=<dir>` (output dirs of `tools/usbimg/build.sh`); `OTAESP_OLD_REF` picks the
  counter-proof commit (default b704734d5, the last main before the fix).
- The guest boots with the `nvme` word: without it the controller is only brought up on demand and `/dev/nvme0`
  cannot be opened before the first mount (an installed Surface boots from the NVMe, so it is always up there).
