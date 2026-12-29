# kernel/drv/usb

USB host controller drivers and their shared helpers.

- `xhci.fi`: xHCI driver (rings, commands, transfers, ports). Isochronous endpoints use rings of 256 TRBs (`X_ISORING`), all others 16. Every poll loop has a wall-clock cap (`tscwait`) and gives up early once `xhcibudget` ran out.
- `xhcibudget.fi`: TSC budget for (re)initializing one controller with interrupts off (resume); see `usbhot.reinit`.
- `usbwin.fi`: per-controller state windows; class drivers that run outside the USB service select their owner window (`usbwin.select`).
- `ehci.fi`, `ehciwin.fi`, `ehcikbd.fi`, `ohci.fi`: legacy controllers. `usbdiag.fi`, `chdiag.fi`: event and attach diagnostics.
- Callers: `kernel/usb/usb/*`. Gates: `xhci`, `usbfull`, `usbmulti`, `usbhot`, `uvcqemu`, `s3dev`.
