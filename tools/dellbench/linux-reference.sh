#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

OUT=$BENCH_DIR/ref
mkdir -p "$OUT"
mount -t debugfs none /sys/kernel/debug 2> /dev/null
dmesg > "$OUT/dmesg.txt"
lspci -nnvvv > "$OUT/lspci-vvnn.txt" 2>&1
lspci -nnvvv -s "${XHCI_BDF#0000:}" > "$OUT/xhci-lspci.txt" 2>&1
lsusb -tv > "$OUT/lsusb-tree.txt" 2>&1
lsusb -v > "$OUT/lsusb-v.txt" 2>&1
cat /sys/kernel/debug/usb/devices > "$OUT/usb-devices.txt" 2>&1
grep -E 'xhci|usb |usbhid|hid-|input:' "$OUT/dmesg.txt" > "$OUT/dmesg-usb.txt"
cat /proc/interrupts > "$OUT/interrupts.txt"
for reg in d0 d4 d8 dc; do printf '%s=%s\n' "$reg" "$(setpci -s "${XHCI_BDF#0000:}" "$reg.l")"; done > "$OUT/xhci-routing.txt"
cat /sys/class/dmi/id/{sys_vendor,product_name,bios_version,bios_date} > "$OUT/dmi.txt" 2>&1
uname -a > "$OUT/uname.txt"
ls -la "$OUT"
