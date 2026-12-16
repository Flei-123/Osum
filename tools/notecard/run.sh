#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
SCALES=${SCALE:-"1 2"}
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq notify"
cat > "$TMPD/script.txt" <<'SEOF'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 4
taste meta_l
warte 5
tippe terminal
warte 3
taste ret
warte 12
tippe notify ev+ jack
taste ret
warte 2
foto 01-toast
warte 8
klickauf glocke
warte 4
foto 02-center
SEOF
run_one() {
    bash tools/design/eh6.sh "$TMPD/$1" res=1280x800 accel=kvm uiscale=$SCALE tafel=nein progs="$PROGS" moreprogs=term \
        drehbuch="$TMPD/script.txt" tbextra="$2" > "$TMPD/$1.log" 2>&1
}
STATUS=0
for SCALE in $SCALES; do
    rm -rf "$TMPD/new" "$TMPD/old"
    run_one new ""
    run_one old "note_old=1"
    if [ -n "${NOTECARD_OUT:-}" ]; then
        mkdir -p "$NOTECARD_OUT/s$SCALE"
        for r in new old; do mkdir -p "$NOTECARD_OUT/s$SCALE/$r"; cp "$TMPD/$r"/*.ppm "$TMPD/$r/serial.txt" "$NOTECARD_OUT/s$SCALE/$r/" 2>/dev/null; done
    fi
    python3 -I tools/notecard/check.py "$TMPD/new" "$TMPD/old" "$SCALE" || STATUS=1
done
exit $STATUS
