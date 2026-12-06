# tools/usbmscperf

Stick-root speed gate: how many read commands the USB mass-storage root needs from the first login screen to the desktop.

- `run.sh`: `STICK_IMG=<new> [OLD_STICK_IMG=<old>] bash tools/usbmscperf/run.sh` (run through `heavy`). Boots the stick on q35 + qemu-xhci + usb-storage, throttled with a QEMU throttle group (default 35 MB/s, 2000 IOPS, a model of a real stick), signs in as `tester` and reads the stick's `rd_operations` from the monitor. The counter-proof boots the old stick: one BOT command per 512-byte sector gives ~70k commands instead of ~3k.
- `drive.sh <img> xhci|ahci`: one boot with timings (`login_screen_s`, `login_to_taskbar_s`) and the stick counters; `ENTRY=modfs` adds `modfs` (RAM copy) to the default entry, `BPS=0` turns the throttle off.
- Code under test: `kernel/usb/usb/mscrun.fi` (multi-sector reads, 32 KiB runs, slow/failed runs step down), called from `kernel/usb/usb.fi`; the failure side is gate `mscstall`.
- QEMU only: real sticks differ in per-command latency and the xHC timing.
