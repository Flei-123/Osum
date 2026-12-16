# tools/usbrndis

QEMU end-to-end gates for the RNDIS driver (`kernel/drv/net/usbnet/usbnet.fi`, bring-up in `kernel/usb/usb/usbdevclass.fi`).

- `run.sh` — bring-up, DHCP, ping, ECM/none controls (`usb-net` behind SLIRP).
- `stress.sh` — ping flood plus a large HTTP download (`SIZE_MB`, default 64) over the RNDIS bulk pipes.

Protocol-level checks (aggregation, padding, truncation): `tools/usbnet/run.sh`.
