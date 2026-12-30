#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/storeui/run.sh -- the Store window on a screen, light + dark, two resolutions, with pictures.
#
#   bash tools/storeui/run.sh [outdir]      (heavy: 4 QEMU runs of tools/store/run.sh section 5, all at once)
#
# Every run is `STORE_FAST=1 STORE_RES=<WxH> STORE_MODE=<light|dark> STORE_SHOTS=<outdir> bash tools/store/run.sh`:
# the same section 5 (grid, search, detail page, install with progress, update, remove) and the PNGs
# s1-grid .. s9-end in <outdir>. tools/storeui/shotcheck.py then asserts on the pictures: the window is
# painted, the light picture is light and the dark one dark, and no run is blank.
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${1:-}" "$OUT"
mkdir -p "$OUT"
fail=0
FIRST_PORT=$(( 20000 + ($$ % 400) * 40 ))   # each run serves its sources on its own ports, see STORE_PORT

store_run() { # mode resolution port
    STORE_FAST=1 STORE_RES=$2 STORE_MODE=$1 STORE_PORT=$3 STORE_SHOTS="$OUT" bash tools/store/run.sh > "$OUT/run-$1-$2.log" 2>&1
}
report() { # mode resolution
    local log="$OUT/run-$1-$2.log"
    echo "== $1 $2 =="
    tail -2 "$log" | head -1
    grep -a "FAIL" "$log" | head -5
    if grep -aq "failed" "$log" && ! grep -aq " 0 failed" "$log"; then fail=1; fi
}

# The runs mostly wait for their guest, one after the other they took 90 minutes.
port=$FIRST_PORT
for mode in light dark; do
    for res in 1024x768 1920x1080; do
        store_run "$mode" "$res" "$port" &
        port=$((port + 10))
    done
done
wait
for mode in light dark; do
    for res in 1024x768 1920x1080; do report "$mode" "$res"; done
done
python3 -I tools/storeui/shotcheck.py "$OUT" || fail=1
echo "pictures: $OUT"
[ "$fail" = 0 ]
