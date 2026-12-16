# gptslot

Gate: installer "beside" view on a GPT whose slot 1 is an empty NTFS partition at the end of the disk
(ESP moved to slot 5). Checks that the area is not offered as free space and that the partition numbers
(`installer: part <No.> ...`, table column "No.") are GPT slots, not list indexes. Counter-proof: slot 1 deleted.

- Entry point: `run.sh` (registered as `gptslot` in `tools/qa/gates.tsv`); run under `/root/jarvis/bin/heavy`.
- Disk layout: `tools/gptview/mkdisk.sh` (laptop layout), then `sgdisk -r 1:5` + new slot 1 behind Recovery.
