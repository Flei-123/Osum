#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

echo "guest:      $(cat "$RUN_DIR/guest" 2>/dev/null || echo -)"
echo "vm:         $(systemctl is-active "$VM_UNIT")"
echo "watchdog:   $(systemctl is-active "$WATCHDOG_UNIT")"
if vm_active; then
    echo "uptime:     $(( $(now_epoch) - $(cat "$RUN_DIR/started") ))s"
    echo "deadline:   in $(( $(cat "$RUN_DIR/deadline" 2>/dev/null || echo 0) - $(now_epoch) ))s"
    echo "passthru:   $(cat "$RUN_DIR/passthrough" 2>/dev/null)"
    echo "qemu cpu:   $(ps -o %cpu= -p "$(vm_pid)")%"
fi
echo "last stop:  $(cat "$RUN_DIR/watchdog_reason" 2>/dev/null || echo -)"
echo "xhci:       driver=$("$BENCH_DIR/vfio.sh" driver) routing=$("$BENCH_DIR/vfio.sh" routing)"
echo "usb (host): $(lsusb | grep -vc 'root hub') devices"
echo "serial:     $(wc -c < "$SERIAL_LOG" 2>/dev/null || echo 0) bytes"
tail -n "${1:-5}" "$SERIAL_LOG" 2>/dev/null | cut -c1-200
