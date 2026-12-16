# measure

Helpers called by `../compare.sh` and used by hand on the Dell.
- `guest_run.py <osum|ubuntu>`: boot one guest headless, time to ready marker on the serial log, then idle sample (per-vCPU host CPU, host busy, load, QEMU RSS).
- `native_run.py`: same idle sample for Ubuntu without a VM (boot time from systemd-analyze).
- `vmstats.py`: /proc readers shared by both.
- `table.py <results.jsonl>`: median per metric and osum/Ubuntu ratio, flags above 1.5x.
- `inputburst.py keys|mouse <count> <gap_ms>`: inject key/mouse events through QMP into the virtual HID; count at the guest from the serial `eingabe:` line (`ta=` presses).
  Rates above about 50 keys/s overrun QEMU's own usb-kbd queue and say nothing about the guest.
