# usbfull

Gate for the xHCI device table. The Surface Laptop 4 PCH xHCI already held six devices, so the boot
stick (the seventh) was dropped in `alloc_dev()` with no trace. The table now holds 12
(`usbbase.MAX_DEV`); a full table is reported as step 15 (`usbdiag.STEP_NO_DEVICE_ENTRY`).

- Entry: `OLD_KERNEL=<old img> tools/usbfull/run.sh [kernel.img]` (via `tools/qa/gates.sh --only usbfull`).
- Case `seven`: hub + 3 HID + 2 storage behind it + a stick on a root port; all must bind.
- Case `overflow`: 15 devices; `/proc/usbsum` shows `f=15/<count>`, the event ring shows `ATTACH-FAIL`
  lines first (`kernel/fs/procusb.fi`).
- Counter-proof: with `OLD_KERNEL` the old kernel binds at most six and never reports step 15.
- Case `dongle`: six entries taken, then a dongle hub with mouse (port 1) and keyboard (port 2) at table indexes 7 and 8; both must bind and use report slots 12..17 (`hidrep.usb_slot`). Counter-proof `OLD_HID_KERNEL`: the old kernel fails both with attach step 13.
- The USB HID report slots (`hidrep.USB_DEV_MAX`) match the device table size (`usbbase.MAX_DEV`, 12): every HID device in the table gets a driver.
