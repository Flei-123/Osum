#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

SECS=${1:-300}
vm_active || die "VM not running"
echo $(( $(now_epoch) + SECS )) > "$RUN_DIR/deadline"
log "watchdog deadline moved to +${SECS}s"
