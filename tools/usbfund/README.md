# tools/usbfund

Gate for the USB found list in `kernel/usb/usb/usbbind.fi` (rows of the `usb` lines in `/proc/drivers`).
`run.sh` boots a stage-0 kernel and checks the boot selftest line `usb: fund ok=4 / 4`.
`USBFUND_KERNEL=<img>` runs an older kernel (counter-proof: the kernel from before the fix prints `1 / 4`).
