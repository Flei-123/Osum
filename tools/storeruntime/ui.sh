#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Store runtime badge UI verification across 100/150/200%, light + dark, list + tiles + WASM detail page.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin STORERUNTIME_UI
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"; summary_guard' EXIT; else mkdir -p "$OUT"; trap summary_guard EXIT; fi
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

# name | res | size | scale | edid | mode | view | detail
CASES=(
    "list100_light|1280x800|1200x700|1||light||1"
    "list150_dark|1920x1080|1500x900|1.5|293x165|dark||0"
    "tiles200_dark|1920x1080|1400x800|2||dark|tiles|0"
)

run_case() {
    local name res size scale edid mode view detail
    IFS='|' read -r name res size scale edid mode view detail <<< "$1"
    local -a env=(
        STORE_FAST=1 STORE_PART=window STORE_CATALOG=runtime STORE_RUNTIME_CHECK=1
        STORE_RUNTIME_DETAIL="$detail" STORE_MODE="$mode" STORE_FIT_CHECK=storelist
        STORE_FIT="$size" STORE_RES="$res" STORE_SHOTS="$OUT/$name" STORE_VIEW="$view"
    )
    if [ -n "$edid" ]; then env+=(STORE_EDID_MM="$edid" STORE_EXPECT_SCALE="$scale"); else env+=(STORE_SCALE="$scale"); fi
    mkdir -p "$OUT/$name"
    env "${env[@]}" /root/jarvis/bin/heavy bash tools/store/run.sh > "$OUT/$name.log" 2>&1
}

for c in "${CASES[@]}"; do run_case "$c" & done
wait

for c in "${CASES[@]}"; do
    IFS='|' read -r name res size scale edid mode view detail <<< "$c"
    echo "== $name ($res, $size, scale $scale, $mode, view=${view:-list}) =="
    if ! grep -aq "^  OK    the window fetched the signed catalog" "$OUT/$name.log"; then
        bad "$name: window never loaded catalog"; tail -5 "$OUT/$name.log" | sed 's/^/        /'; continue
    fi
    if ! grep -aq "^  OK    runtime badge 'WASM · Sandbox' is painted" "$OUT/$name.log"; then
        bad "$name: missing WASM badge"; grep -a "^  FAIL" "$OUT/$name.log" | head -6 | sed 's/^/        /'; continue
    fi
    if ! grep -aq "^  OK    runtime badge 'Nativ' is painted" "$OUT/$name.log"; then
        bad "$name: missing Nativ badge"; continue
    fi
    if [ "$detail" = 1 ]; then
        if ! grep -aq "^  OK    WASM detail page shows sandbox safety line" "$OUT/$name.log"; then
            bad "$name: WASM detail safety/permissions check failed"
            grep -a "^  FAIL" "$OUT/$name.log" | head -6 | sed 's/^/        /'
            continue
        fi
    fi
    if [ -z "$view" ] && grep -aq "^  FAIL" "$OUT/$name.log"; then
        bad "$name: list geometry checks failed"
        grep -a "^  FAIL" "$OUT/$name.log" | head -6 | sed 's/^/        /'
        continue
    fi
    ok "$name: runtime badges and layout verified"
done

summary_emit "$pass" "$fail" "${#CASES[@]}"
summary_exit_status
