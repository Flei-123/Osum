# tools/usbnet

Host-side gate for the USB-tethering protocol library `lib/usbnet/rndis.fi`.

- `run.sh` — entry point: oracle (`oracle.fi`, golden encodings and bounds), walker fuzz (`rxwalk.fi` + `fuzz.py`), mutation controls, wiring checks.
- `fuzz.py` — differential fuzz of the aggregated bulk-IN walker against an independent Python reference.
- `qemu.sh` — CDC-ECM end to end; RNDIS end to end is `tools/usbrndis`.
