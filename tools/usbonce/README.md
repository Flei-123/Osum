# tools/usbonce

Gate `usbonce` (tools/qa/gates.tsv): every xHCI controller is initialised exactly once per boot.

- `run.sh`: two and three xHCI controllers in QEMU, counts the bring-up line per unit; counter-proof builds a
  kernel that brings the primary up twice and expects red. `OLD_KERNEL=<mb>` adds the boot time comparison.
- Kernel side: `kernel/usb/usb/usbstart.fi`.
