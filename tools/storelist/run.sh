#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Store list view: the window starts in the list view (store.view=list in /etc/settings.db) and its rects are
# measured at scale 1, 1.5 and 2, in a narrow window that scrolls, and against a window that starts in tiles.
# The list cases set nothing: they check the shipped default (store.view defaults to list).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin STORELIST
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"; summary_guard' EXIT; else mkdir -p "$OUT"; trap summary_guard EXIT; fi
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

# name | panel resolution | window size in pixels | scale | panel size in mm (EDID, empty = boot word) | list view
CASES=(
    "s1|1280x800|1200x700|1||yes"
    "s2|1920x1080|1400x800|2||yes"
    "s15|1920x1080|1500x900|1.5|293x165|yes"
    "narrow|1280x800|700x350|1||yes"
    "tiles|1280x800|1200x700|1||no"
)

run_case() {
    local name res size scale edid list
    IFS='|' read -r name res size scale edid list <<< "$1"
    local -a env=(STORE_FAST=1 STORE_PART=window STORE_FIT_CHECK=storelist STORE_FIT="$size" STORE_RES="$res" STORE_SHOTS="$OUT/$name")
    # empty = the shipped default, which is the list
    if [ "$list" = yes ]; then env+=(STORE_VIEW= STORE_FIT_CLICK=1); else env+=(STORE_VIEW=tiles); fi
    if [ -n "$edid" ]; then env+=(STORE_EDID_MM="$edid" STORE_EXPECT_SCALE="$scale"); else env+=(STORE_SCALE="$scale"); fi
    mkdir -p "$OUT/$name"
    env "${env[@]}" /root/jarvis/bin/heavy bash tools/store/run.sh > "$OUT/$name.log" 2>&1
}

for c in "${CASES[@]}"; do run_case "$c" & done
wait

for c in "${CASES[@]}"; do
    IFS='|' read -r name res size scale edid list <<< "$c"
    echo "== $name: $res, window $size, scale $scale =="
    if ! grep -aq "^  OK    the window fetched the signed catalog" "$OUT/$name.log"; then
        bad "$name: the store window never showed its programs"; tail -5 "$OUT/$name.log" | sed 's/^/        /'; continue
    fi
    if [ "$list" = no ]; then
        # Counter-probe: a window in tile view must be refused by the list checks.
        grep -aq "FAIL  the list view is one column" "$OUT/$name.log" && ok "counter-probe: the tile view fails the list checks" || bad "counter-probe: the tile view passed the list checks"
        continue
    fi
    if grep -aq "^  FAIL" "$OUT/$name.log"; then
        bad "$name: list checks failed"; grep -a "^  FAIL" "$OUT/$name.log" | head -6 | sed 's/^/        /'
    else
        ok "$name: rows, action buttons, sort header, view buttons and edges are where the list geometry puts them, a tap on a blank spot of a row opens it"
    fi
done
summary_emit "$pass" "$fail" "${#CASES[@]}"
summary_exit_status
