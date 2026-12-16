#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

TIMEOUT_SECS=${1:-$WATCHDOG_SECS}
RELEASE_ON_HANG=${2:-1}
POLL_SECS=2
VM_START_GRACE_SECS=40
HANG_REPORT_GRACE_SECS=8
DEADLINE_FILE=$RUN_DIR/deadline
HANG_MARKER='hang: detected'

echo $(( $(now_epoch) + TIMEOUT_SECS )) > "$DEADLINE_FILE"

wait_for_vm() {
    local waited=0
    while ! vm_active; do
        sleep 1
        waited=$((waited + 1))
        if [ "$waited" -ge "$VM_START_GRACE_SECS" ]; then return 1; fi
    done
    return 0
}

stop_vm() {
    log "watchdog: $1 - stopping VM, returning controllers"
    echo "$1" > "$RUN_DIR/watchdog_reason"
    kill_vm || log "watchdog: VM did not die"
    "$BENCH_DIR/release.sh"
}

wait_for_vm || { log "watchdog: VM never started"; "$BENCH_DIR/release.sh"; exit 0; }
while vm_active; do
    if [ "$(now_epoch)" -ge "$(cat "$DEADLINE_FILE")" ]; then stop_vm "deadline reached"; exit 0; fi
    if [ "$RELEASE_ON_HANG" = 1 ] && grep -aq "$HANG_MARKER" "$SERIAL_LOG" 2>/dev/null; then
        sleep "$HANG_REPORT_GRACE_SECS"
        stop_vm "guest reported hang"
        exit 0
    fi
    sleep "$POLL_SECS"
done
log "watchdog: VM ended on its own"
