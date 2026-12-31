#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
KEEP=${PIXELGUARD_KEEP:-}
MIN_CHECKS=${PIXELGUARD_MIN_CHECKS:-150}
MAX_US=${PIXELGUARD_MAX_US:-400000}
PROBES=${PIXELGUARD_PROBES:-1 2 3 4 5}
FRAME_US=${PIXELGUARD_FRAME_US:-16667}
# 800 rows in slices of 16
SAMPLE_MIN_CHECKS=50

section() { printf '== %s ==\n' "$1"; }
tally() {
    local rc=$1 name=$2
    if [ "$rc" -eq 0 ]; then pass=$((pass+1)); else fail=$((fail+1)); fi
    printf '  %s: %s\n' "$name" "$([ "$rc" -eq 0 ] && echo green || echo RED)"
}

. tools/lib/firnenv.sh
BUILD="$TMPD/build"

shoot() {
    local name=$1 plan=$2 extra=$3
    mkdir -p "$TMPD/$name"
    DESIGNBUILD="$BUILD" AUDIT_MEM=1024 bash tools/design/audit.sh "$TMPD/$name/o" accel=kvm uitrace=yes halt=400 \
        drehbuch="$plan" extra="$extra" > "$TMPD/$name/o.log" 2>&1
    if [ -n "$KEEP" ]; then
        mkdir -p "$KEEP/$name"
        cp "$TMPD/$name/o/serial.txt" "$KEEP/$name/" 2>/dev/null
        cp "$TMPD/$name/o/"*.png "$KEEP/$name/" 2>/dev/null
    fi
}

shoot_term() {
    local name=$1 plan=$2 extra=$3
    mkdir -p "$TMPD/$name"
    EH_MKFS_EXTRA="/proc/" DESIGNBUILD="$BUILD" bash tools/design/eh6.sh "$TMPD/$name/o" res=1280x800 accel=kvm tafel=nein moreprogs=term \
        "extra=vfs lang=en $extra" drehbuch="$plan" > "$TMPD/$name/o.log" 2>&1
    if [ -n "$KEEP" ]; then
        mkdir -p "$KEEP/$name"
        cp "$TMPD/$name/o/serial.txt" "$KEEP/$name/" 2>/dev/null
        cp "$TMPD/$name/o/"*.ppm "$KEEP/$name/" 2>/dev/null
    fi
}

run_clean() {
    local name=$1
    shoot "$name" "tools/pixelguard/$name.txt" "pixelguard=all"
    if [ -s "$TMPD/$name/o/serial.txt" ]; then
        python3 -I tools/pixelguard/judge.py clean "$TMPD/$name/o/serial.txt" "$MIN_CHECKS" "$MAX_US"
        tally $? "$name"
    else
        tally 1 "$name (no serial: $(tail -n 2 "$TMPD/$name/o.log" | tr '\n' ' '))"
    fi
}

finish() {
    echo
    echo "PIXELGUARD: $pass green, $fail red"
    [ "$fail" -eq 0 ]
}

section "1. more glass on the screen than the blur cache has slots: every composed frame still equals the reference render"
run_clean manyglass
if [ "${PIXELGUARD_ONLY:-}" = manyglass ]; then
    finish
    exit
fi

section "1b. clean run: every composed frame equals the reference render"
run_clean clean

section "1c. the Settings switch mode (one slice per frame) never holds the desktop longer than a frame"
shoot sample tools/pixelguard/clean.txt "pixelguard"
if [ -s "$TMPD/sample/o/serial.txt" ]; then
    python3 -I tools/pixelguard/judge.py sample "$TMPD/sample/o/serial.txt" "$SAMPLE_MIN_CHECKS" "$FRAME_US"
    tally $? "sample budget"
else
    tally 1 "sample budget (no serial)"
fi
# The second look comes 24 painted frames later, so the probe keeps the pointer moving after the fault.
{
    grep -v '^foto' tools/pixelguard/bug.txt
    for i in $(seq 1 60); do
        echo "fahre $((300 + i * 8)),300"
        echo "fahre $((900 - i * 8)),500"
    done
    echo "foto 01-end"
} > "$TMPD/slicebug.txt"
shoot samplebug "$TMPD/slicebug.txt" "pixelguard pgfreeze pgbug=1"
if [ -s "$TMPD/samplebug/o/serial.txt" ]; then
    python3 -I tools/pixelguard/judge.py probe 1 "$TMPD/samplebug/o/serial.txt"
    tally $? "sample probe 1"
else
    tally 1 "sample probe 1 (no serial)"
fi

for n in $PROBES; do
    section "2.$n counter-probe pgbug=$n must be detected"
    shoot "bug$n" tools/pixelguard/bug.txt "pixelguard=all pgfreeze pgbug=$n"
    if [ -s "$TMPD/bug$n/o/serial.txt" ]; then
        python3 -I tools/pixelguard/judge.py probe "$n" "$TMPD/bug$n/o/serial.txt"
        tally $? "probe $n"
    else
        tally 1 "probe $n (no serial)"
    fi
done

section "3. Settings switch debug.pixelguard: on, off, on (boot without the word)"
cat > "$TMPD/switch.txt" <<'EOT'
warte 12
klick 45,749
warte 3
klickauf start_Settings
warte 12
klicksuche srecttabx 140,300
warte 2
fahre 700,400
warte 2
warte 1
warte 2
rad -20
warte 2
warte 2
warte 2
klicksuche srecttabp 700,400
warte 2
warte 3
foto c-0
klickauf srectmpgd
warte 6
fahre 300,300
fahre 600,200
warte 3
taste f12
warte 2
klickauf srectmpgd
warte 4
klickauf srectmpgd
warte 6
fahre 300,300
fahre 600,200
warte 3
taste f12
warte 3
foto c-on2
EOT
shoot_term switch "$TMPD/switch.txt" ""
if [ -s "$TMPD/switch/o/serial.txt" ]; then
    python3 -I tools/pixelguard/judge.py switch "$TMPD/switch/o/serial.txt"
    tally $? "switch"
else
    tally 1 "switch (no serial)"
fi

section "4. /proc/frames shows frames.pixelguard.*"
cat > "$TMPD/proc.txt" <<'EOT'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 8
fahre 100,100
warte 1
fahre 600,300
warte 1
taste ctrl-shift-t
warte 6
tippe grep -c pixelguard /proc/frames
taste ret
warte 4
tippe grep pixelguard /proc/frames
taste ret
warte 10
foto proc
EOT
shoot_term proc "$TMPD/proc.txt" "pixelguard=all"
python3 -I - "$TMPD/proc/o/proc.ppm" "$TMPD/proc/crop.png" <<'PY'
import sys
from PIL import Image, ImageOps
im = Image.open(sys.argv[1]).convert("L")
im = ImageOps.invert(im.crop((20, 70, 600, 460)))
im.resize((im.width * 3, im.height * 3)).save(sys.argv[2])
PY
txt=$(tesseract "$TMPD/proc/crop.png" - --psm 6 2>/dev/null | sed -e 's/card[ _]checks/card_checks/I' -e 's/card[ _]bad/card_bad/I')
rc=0
for k in mode checks bad unstable pending skipped px card_checks card_bad x0 y0 x1 y1 win us renders; do
    pat=$(echo "$k" | sed -e 's/1/[1lI]+/')
    if echo "$txt" | grep -qiE "pixelguard\. *$pat "; then
        :
    else
        printf '  FAIL  /proc/frames line frames.pixelguard.%s not readable on screen\n' "$k"
        rc=1
    fi
done
[ "$rc" -eq 0 ] && printf '  OK    all 16 frames.pixelguard.* lines are readable on screen\n'
mode=$(echo "$txt" | grep -i "pixelguard\. *mode " | head -1 | grep -o '[0-9]*$')
checks=$(echo "$txt" | grep -i "pixelguard\. *checks " | head -1 | grep -o '[0-9]*$')
[ "${mode:-}" = "2" ] && printf '  OK    frames.pixelguard.mode=2\n' || { printf '  FAIL  frames.pixelguard.mode=%s (want 2)\n' "${mode:-}"; rc=1; }
[ -n "${checks:-}" ] && [ "$checks" -gt 0 ] && printf '  OK    frames.pixelguard.checks=%s\n' "$checks" || { printf '  FAIL  frames.pixelguard.checks=%s\n' "${checks:-}"; rc=1; }
tally $rc "procfs"

finish
