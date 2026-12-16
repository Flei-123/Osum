# tools/usbmulti

Gate `usbmulti` (tools/qa/gates.tsv): several USB host controllers served at once.

- `run.sh`: HID on two/three xHCI, OHCI and EHCI pairs, stick on a second EHCI, `onehc` counter-proofs; calls `tether.sh` at the end.
- `tether.sh`: usbredir phone model `xiaomi-rndis` (2717:FF88, RNDIS E0/01/03 + ADB FF/42/01) on the SECOND xHCI, DHCP lease and ping; `onehc` gets no lease.
- Kernel side: `kernel/drv/usb/usbwin.fi` (per-controller windows), `kernel/usb/usb/usbbase.fi` `secondary_capable` (which drivers may bind off the primary).
