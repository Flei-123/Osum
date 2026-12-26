# kernel/usb/usb

xHCI device layer: controller bring-up (`usbstart`), device table (`usbbase`), device bring-up (`usbdevenum` enumeration/endpoints, `usbdevclass` per-class start, `usbdevbase` shared consts), enumeration and class binding (`usbbind`), hot-plug (`usbhot`, `usbgone`, `usbwatch`, `usblink`), and the mass-storage read path.

- `mscrun.fi`: multi-sector stick reads through a bounce buffer. Run length steps 64 -> 16 -> 1 sectors when a command fails or is slow (sticky); boot word `nomscrun` pins one command per sector.
- `mscreg.fi`: stick registry shared by all xHCI windows (block index -> owning window + device); every transfer selects the owner window first (`mscreg.enter`).
- `mscstall.fi`: stall tracking per stick. Reads, writes and cache flushes without an answer for longer than `STALL_MS` declare the stick stalled: every command fails fast (one probe per `PROBE_MS`) and the bound hook draws the notice screen (`block/rootnote.stall_notice`).
- `usbbind.bot` records the last failed BOT step and code (`last_failed_step`, `last_failed_code`), shown on the notice screen by `block/rootdiag`.
- `usbuvc.fi`: UVC camera bind (config walk, judged in a scratch record, endpoint armed; no stream at bind). The stream start and the endpoint retune live in `kernel/drv/video/uvc` (docs: its README); gates `uvcqemu`, `uvcpaths`, `uvcmutant`.
- `xhcipm.fi`: opt-in runtime PM (boot word `xhcirpm`): an idle controller (no port connected, no device or hub) is halted and parked in D3hot after 5 s; PME or a 20 s probe wakes it and `usbhot.reinit` brings it back. Called from `usbhot.pm_step`; per window state; gate `xhcipm` (docs/INTEL-GPU.md 22.8).
- Called from `kernel/usb/usb.fi`; gates `usbmscperf`, `mscstall`, `usbfull`.

Hot-plug attach retries: a port keeps retrying a failed enumeration three times before it is parked, thirty times when the last device seen there had the Intel vendor id (the CNVi Bluetooth function re-enumerates after every Wi-Fi reset). Each failed attach logs `usb hot: attach failed, step,rc:` with the failing step and its value.

A port that keeps failing is parked for good (`usbhot` `fail_streak`, twice the retry limit): the streak survives the port bouncing itself, and the port stays driverless (`port driverless, unplug it to try again`) until it was empty for `PARK_RELEASE_TICKS`. Parked ports are skipped by the periodic rescan, so a camera that can never enumerate costs no wake-ups.

Resume: `usbhot.reinit` runs every controller under `xhcibudget` (4 s of TSC time with interrupts off); a controller that overruns is logged (`controller too slow after resume, unit:`), a window other than the primary is switched off until the next resume.

Controller bring-up (`usbstart`): every xHCI controller is initialised and enumerated exactly once per boot, each in its own register window (`drv/usb/usbwin`); every driver binds on any of them and records its owner window (usbnet, btusb, uvc, mscreg, USB audio). The primary is picked from the results afterwards: it only is the window for code that never selects one (`/proc`, `usbwatch`). Gates `usbonce`, `usbmulti`, `hidpunkte`, `uvcqemu` (cases `second`, `v4l2second`).
