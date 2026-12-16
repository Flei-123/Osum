#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

RELEASE_TIMEOUT_SECS=20

for bdf in $(cat "$RUN_DIR/passthrough" 2>/dev/null); do
    timeout "$RELEASE_TIMEOUT_SECS" "$BENCH_DIR/vfio.sh" release "$bdf" || log "release of $bdf timed out"
done
: > "$RUN_DIR/passthrough"
rm -f "$RUN_DIR"/*.sock
[ -s "$SERIAL_LOG" ] && cp -f "$SERIAL_LOG" "$LOG_DIR/serial-last.log"
log "release done; xhci driver: $("$BENCH_DIR/vfio.sh" driver)"
