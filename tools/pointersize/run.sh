#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/pointersize/run.sh -- gate for the pointer size setting (pointer.size, /etc/mouse.conf `pointersize`).
#
#   bash tools/pointersize/run.sh [uiscale]      (run via /root/jarvis/bin/heavy)
#
# Boots the desktop once per size step 1..4 with /etc/mouse.conf set, takes a picture with the pointer at a fixed spot and one with
# it parked elsewhere, and measures the pointer from the difference (check.py). KEEP=<dir> keeps the pictures for the report.
set -uo pipefail
cd "$(dirname "$0")/../.."
SCALE=${1:-1}
RES=1920x1080
[ "$SCALE" = 2 ] && RES=2560x1440
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
fails=0
for level in ${LEVELS:-1 2 3 4}; do
    printf 'speed=100\naccel=0\npointersize=%d\n' "$level" > "$TMPD/mouse$level.conf"
    bash tools/design/eh6.sh "$TMPD/l$level" res=$RES accel=kvm uiscale=$SCALE \
        drehbuch=tools/pointersize/script.txt "xfile=/etc/mouse.conf=$TMPD/mouse$level.conf" > "$TMPD/l$level.log" 2>&1
    echo "== scale $SCALE, step $level =="
    base=""
    [ "$level" != 1 ] && [ -d "$TMPD/l1" ] && base="$TMPD/l1"
    python3 -I tools/pointersize/check.py "$SCALE" "$level" "$TMPD/l$level" $base || fails=$((fails + 1))
    if [ -n "${KEEP:-}" ]; then mkdir -p "$KEEP/s${SCALE}l$level"; cp "$TMPD/l$level"/*.ppm "$KEEP/s${SCALE}l$level"/ 2>/dev/null; fi
done
echo "POINTERSIZE scale $SCALE: $fails step(s) failed"
[ "$fails" = 0 ]
