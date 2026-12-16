# tools/productboot

Purpose: the product kernel (`tools/build-kernel.sh --product`, the one `tools/usbimg/build.sh` puts on every stick) must boot under OVMF
(q35, SMP 4, xHCI usb-storage, 1920x1080) to the desktop with the wallpaper painted. Gates usually build without `--product`, so this
gate is the one that sees the delivered kernel.

- Entry point: `heavy bash tools/productboot/run.sh` (env `STICK_IMG`, `KERNEL`, `BAD_KERNEL`, `KEEP=1`).
- `wallpaper.py <screendump>`: exit 0 if the desktop area holds more than 1000 colours.
- Counter-proof: a kernel built with `OSUM_BOOTTESTS=off` (empty self-test twins, `kernel/init/README.md`) gets almost no interrupts (`irq=` on the last `osum` serial line: 4 vs 239). Its first desktop frame may still show the wallpaper (since the deskicons landing), so the wallpaper is not the discriminator.
- Registered in `tools/qa/gates.tsv` as `productboot`.
