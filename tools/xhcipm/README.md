# tools/xhcipm

Gate `xhcipm` for the opt-in xHCI runtime PM (`kernel/usb/usb/xhcipm.fi`, boot word `xhcirpm`).

- `run.sh`: desktop boot with `qemu-xhci` and no USB device. Run 1 (word on): the idle controller is parked in D3hot, or, when QEMU's xHCI has no PCI PM capability, left alone (safe fallback); Run 1b (`xhcisimpm`, test word): park and probe wake without the D3 writes, no kernel exception. NOT checked in QEMU: that a keyboard enumerates after the wake. Run 2 (control): no `xhci pm` line without the word.
- Run with `/root/jarvis/bin/heavy bash tools/xhcipm/run.sh`; `XHCIPM_IMG=<kernel image>` skips the kernel build.
- Docs: `docs/INTEL-GPU.md` 22.8.
