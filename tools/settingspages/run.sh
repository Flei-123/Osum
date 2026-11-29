#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
HALT_SECONDS=480
RES=1920x1080
EDID150=$(python3 -I tools/fracscale/edid.py 293 165)
PAGES="personalization display wi-fi mouse accounts time apps privacy update about"
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

drehbuch() {
    echo "warte 12"
    echo "klick 24,$((${RES#*x}-20))"
    echo "warte 3"
    echo "klickauf start_Settings"
    echo "warte 12"
    echo "warteauf settings: nav route=settings://personalization page=0 || 90"
    for p in $PAGES; do
        echo "taste ctrl-f"
        echo "tippe $p"
        echo "warte 2"
        echo "taste ret"
        echo "warte 4"
        echo "foto page_$p"
        for ((k = 0; k < ${#p}; k++)); do echo "taste backspace"; done
    done
    echo "taste ctrl-f"
    echo "tippe display"
    echo "warte 2"
    echo "taste ret"
    echo "warte 4"
    echo "foto night_before"
    echo "warteauf settings: rect name=dnight || 60"
    echo "klickauf srectdnight"
    echo "warte 3"
    echo "foto night_after"
}

run_case() {
    local name=$1 scale=$2 extra=$3 build=$4
    local dir="$OUT/$name"
    mkdir -p "$dir"
    drehbuch > "$OUT/$name.txt"
    (DESIGNBUILD="$build" bash tools/design/audit.sh "$dir" accel=kvm uitrace=yes gpu=vmsvga extra="disp $extra" \
        uiscale="$scale" res="$RES" halt=$HALT_SECONDS drehbuch="$OUT/$name.txt" > "$OUT/$name.audit.log" 2>&1)
}

run_case s1 1 "" "$DESIGNBUILD"
cp -a "$DESIGNBUILD" "$OUT/build-s150"
cp -a "$DESIGNBUILD" "$OUT/build-s2"
run_case s150 "" "edid=$EDID150" "$OUT/build-s150" &
run_case s2 2 "" "$OUT/build-s2" &
wait

for n in s1 s150 s2; do
    line=$(python3 -I tools/settingspages/check.py "$OUT/$n" $PAGES)
    status=$?
    echo "$line" | sed 's/^/  | /'
    if [ $status -eq 0 ]; then ok "$n: all pages distinct, content inside the window, night toggle inside its card and clicking flips it"; else bad "$n: $(echo "$line" | grep -a FAIL | head -3 | tr '\n' ';')"; fi
    c=$(grep -acE 'CRASH|EXCEPTION' "$OUT/$n/serial.txt" 2>/dev/null; true)
    [ "${c:-0}" = 0 ] || bad "$n: crash lines $c"
done
echo "SETTINGSPAGES: $pass passed, $fail failed"
[ "$fail" = 0 ]
