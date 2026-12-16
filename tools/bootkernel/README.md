# bootkernel

Gate: the installer takes the kernel from `/proc/bootkernel` (multiboot module 1, stick menu line
`module /osum.mb`, kernel side `kernel/ldr/bootkern.fi`) when the live root has no `/boot/osum.mb` and no
stick ESP is reachable. CLI dual boot install (`dualcli`) beside Windows: the ESP kernel must be byte-equal to
the image kernel. Counter-proof: same boot without the module refuses with "kernel image missing", disk untouched.

- Entry point: `run.sh` (registered as `bootkernel` in `tools/qa/gates.tsv`); run under `/root/jarvis/bin/heavy`.
- Disk: `tools/gptview/mkwindisk.sh` (HP layout, fake Windows ESP, free gap).
