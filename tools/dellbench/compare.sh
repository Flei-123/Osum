#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

ROUNDS=${ROUNDS:-3}
GUESTS=${GUESTS:-"osum ubuntu"}
RESULT_DIR=$BENCH_DIR/results
STAMP=$(date +%Y%m%d-%H%M%S)
RESULTS=$RESULT_DIR/$STAMP.jsonl
MEASURE_DIR=$BENCH_DIR/measure

mkdir -p "$RESULT_DIR"
vm_active && die "VM running, stop.sh first"
: > "$RESULTS"
for round in $(seq 1 "$ROUNDS"); do
    for guest in $GUESTS; do
        log "round $round/$ROUNDS guest=$guest"
        python3 -I "$MEASURE_DIR/guest_run.py" "$guest" >> "$RESULTS" || log "run failed: $guest"
    done
done
python3 -I "$MEASURE_DIR/native_run.py" >> "$RESULTS"
python3 -I "$MEASURE_DIR/table.py" "$RESULTS" | tee "$RESULT_DIR/$STAMP.md"
log "raw: $RESULTS"
