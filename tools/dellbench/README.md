# dellbench (installed on the Dell as /opt/osumbench)

Test bench on the Boss's Dell OptiPlex 9020 (Ubuntu 26.04 host, helper `DELL-UBUNTU` as root).
osum or an Ubuntu guest runs as a KVM guest; the real xHCI 00:14.0 can be handed to the guest via VFIO.
The NIC (00:19.0, the helper's uplink) and SATA (RAID mode) are never passed through.

## Commands (run as root on the Dell)
- `start.sh [--guest osum|ubuntu] [--xhci] [--hda] [--display gtk|none] [--timeout S] [--ps2] [--keep-disk]`
  - virtual mode (no flags): virtual xHCI + usb-kbd/usb-mouse, GTK window on the desktop of `justin`.
  - `--xhci`: real controller to the guest. Needs the GTK window (so the Boss sees osum) and starts the watchdog first.
- `stop.sh`: TERM, then KILL after 5 s, controller returned to Ubuntu.
- `status.sh [N]`: unit state, watchdog deadline, xHCI driver + routing registers, last N serial lines.
- `extend.sh [S]`: move the watchdog deadline to now+S.
- `swap.sh <img|img.xz>` or `swap.sh --kernel osum.mb [--root root.img] [--restart]`: new image / new kernel in seconds (mtools on the ESP, 2048-sector offset).
- `shot.sh [out.png]`: QMP screendump of the guest.
- `qmp.py <cmd> [json]` / `qmp.py hmp <text>`: QMP/monitor access (`run/qmp.sock`, `run/mon.sock`).
- `vfio.sh bind|release|routing|driver [bdf]`.
- `compare.sh`: whole suite (ROUNDS=3, GUESTS="osum ubuntu"), results in `results/<stamp>.{jsonl,md}`.
- `linux-reference.sh`: dmesg, lspci -vvnn, lsusb -v, usb debugfs into `ref/`.

## Safety design
- VM runs as transient unit `osumbench-vm`; `ExecStopPost=release.sh` returns the controller however QEMU ends (also kill -9).
- Watchdog unit `osumbench-wd`: hard deadline (default 180 s, `--timeout`), also stops on serial `hang: detected`.
  Proven with a SIGSTOP-frozen guest: back to `xhci_hcd` and the USB devices re-enumerated ~9 s after the deadline.
- Never use `systemctl stop` on a SIGSTOPped QEMU (stalled once); `kill_vm` in `lib.sh` escalates to KILL.
- SSH from the server is impossible; everything goes through the helper. Files reach the Dell via a one-time URL
  under `client/deploy/` that is deleted after the download.

## Files
- Serial log of the current run: `serial.log` (previous ones in `logs/`). Guest disk: `disk.qcow2`. Images: `images/`.
- Guest as JARVIS device: the osum guest registers as `LIVE-*` (use full program paths, e.g. `/bin/cat /proc/inputdiag`).
- Measure points inside osum: `/proc/inputdiag`, `/proc/tickgap`, `/proc/vfscview`.
