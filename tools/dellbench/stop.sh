#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

systemctl stop "$WATCHDOG_UNIT" 2>/dev/null
kill_vm || log "VM did not die"
"$BENCH_DIR/release.sh"
log "stopped"
