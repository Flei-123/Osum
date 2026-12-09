# kernel/usb/usb

xHCI device layer: device table (`usbbase`), device bring-up (`usbdevenum` enumeration/endpoints, `usbdevclass` per-class start, `usbdevbase` shared consts), enumeration and class binding (`usbbind`), hot-plug (`usbhot`, `usbgone`, `usbwatch`, `usblink`), and the mass-storage read path.

- `mscrun.fi`: multi-sector stick reads through a bounce buffer. Run length steps 64 -> 16 -> 1 sectors when a command fails or is slow (sticky); boot word `nomscrun` pins one command per sector.
- `mscstall.fi`: stall tracking. A read failure streak longer than `STALL_MS` declares the stick stalled: reads fail fast (one probe per `PROBE_MS`) and the bound hook draws the notice screen (`block/rootnote.stall_notice`).
- `usbbind.bot` records the last failed BOT step and code (`last_failed_step`, `last_failed_code`), shown on the notice screen by `block/rootdiag`.
- Called from `kernel/usb/usb.fi`; gates `usbmscperf`, `mscstall`, `usbfull`.

Hot-plug attach retries: a port keeps retrying a failed enumeration three times before it is parked, thirty times when the last device seen there had the Intel vendor id (the CNVi Bluetooth function re-enumerates after every Wi-Fi reset). Each failed attach logs `usb hot: attach failed, step,rc:` with the failing step and its value.
