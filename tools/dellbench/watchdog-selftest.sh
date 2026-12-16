#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

TIMEOUT_SECS=25
FREEZE_AFTER_SECS=12
MAX_WAIT_SECS=60

"$BENCH_DIR/start.sh" --guest osum --xhci --timeout "$TIMEOUT_SECS" || exit 1
sleep "$FREEZE_AFTER_SECS"
kill -STOP "$(vm_pid)"
for _ in $(seq 1 "$MAX_WAIT_SECS"); do
    vm_active || break
    sleep 1
done
sleep 3
driver=$("$BENCH_DIR/vfio.sh" driver)
echo "driver=$driver reason=$(cat "$RUN_DIR/watchdog_reason")"
[ "$driver" = xhci_hcd ] && echo PASS || { echo FAIL; exit 1; }
