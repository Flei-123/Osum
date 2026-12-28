#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/batticon/run.sh -- the tray battery as the shared fUi cell (number inside): green while charging or on mains,
# red at 15 % or less. Scale 1 and 2, pixel checks per state, with a counter-proof.
#   bash tools/batticon/run.sh [<keep-dir>]
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
KEEP=${1:-}
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
pass=0; fail=0
CASES=("a discharging 88 0 87 1" "b charging 88 1 87 1" "c plugged 101 2 100 1" "d low 16 0 15 1" "e charging 88 1 87 2" "f low 16 0 15 2")
for line in "${CASES[@]}"; do
    set -- $line
    ( /root/jarvis/bin/heavy bash tools/trayraster/shot.sh "$D/$1" 1280x800 "${6}" "$3" "$4" > "$D/$1.log" 2>&1 ) &
done
wait
for line in "${CASES[@]}"; do
    set -- $line
    echo "== $1. $2, ${5} %, scale ${6}"
    python3 -I tools/batticon/check.py "$D/$1" "$2" "$5" "${6}" | tee "$D/$1.res"
    n=$(grep -c '^  OK' "$D/$1.res"); f=$(grep -c '^  FAIL' "$D/$1.res")
    pass=$((pass+n)); fail=$((fail+f))
    [ -n "$KEEP" ] && { mkdir -p "$KEEP/$1"; cp "$D"/$1/* "$KEEP/$1/" 2>/dev/null; }
done
echo "== counter-proof: the discharging shot judged as charging must go red (no green fill)"
python3 -I tools/batticon/check.py "$D/a" charging 87 1 > "$D/counter.res" 2>&1
if grep -q '^  FAIL  charging: green charge fill' "$D/counter.res"; then
    echo "  OK    counter-proof: the missing green fill is found"; pass=$((pass+1))
else
    echo "  FAIL  counter-proof stayed green"; fail=$((fail+1))
fi
echo
echo "BATTICON: $pass passed, $fail failed"
[ "$fail" = 0 ]
