#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
cleanup() { rm -rf "$TMPD"; }
trap cleanup EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"
REGION=${WPE_REGION:-"800 120 280 620"}

python3 -I - "$TMPD/wpe.mov" <<'PY'
import struct, sys
w, h, n = 64, 36, 13
out = bytearray(b"OVID" + struct.pack("<IIII", w, h, 10, n))
for f in range(n):
    for y in range(h):
        for x in range(w):
            out += bytes(((x * 4 + f * 20) & 255, (y * 7) & 255, (255 - f * 20) & 255, 255))
open(sys.argv[1], "wb").write(out)
PY

printf 'type=image\n' > "$TMPD/base.conf"
printf 'type=animated\nscene=stars\nfps=30\n' > "$TMPD/stars.conf"
printf 'type=animated\nscene=stars\nfps=30\nsim=covered\n' > "$TMPD/covered.conf"
printf 'type=animated\nscene=stars\nfps=30\nsim=battery\nbattery=1\n' > "$TMPD/battery.conf"
printf 'type=animated\nscene=waves\nfps=30\nbudget=3\n' > "$TMPD/waves.conf"
printf 'type=video\nfile=/etc/wpe.mov\nfps=30\n' > "$TMPD/video.conf"

cat > "$TMPD/dreh.txt" <<EOT
warteauf 'wpe: conf' || 150
warteauf 'launcher: ready' || 120
warte 4
foto a0
warte 4
foto a1
warte 4
foto a2
taste meta_l
warte 5
tippe terminal
warte 3
taste ret
warte 12
warte 1
tippe ps
taste ret
warte 40
tippe ps
taste ret
warte 40
tippe ps
taste ret
warte 40
EOT

run_arm() { # <name>
    mkdir -p "$TMPD/$1"
    EH_ETC_EXTRA="/etc/wpe.conf=$TMPD/$1.conf@0644 /etc/wpe.mov=$TMPD/wpe.mov@0644" \
    DESIGNBUILD="$TMPD/$1/build" bash tools/design/eh6.sh "$TMPD/$1/o" res=1280x800 accel=kvm \
        progs="$PROGS" drehbuch="$TMPD/dreh.txt" > "$TMPD/$1/o.log" 2>&1
}
for a in base stars covered battery waves video; do run_arm "$a" & done
wait

diffpix() { # <a.ppm> <b.ppm> <x> <y> <w> <h>
    python3 -I - "$@" <<'PY'
import sys
def load(p):
    d = open(p, "rb").read(); f = []; at = 2
    while len(f) < 3:
        while d[at:at+1].isspace(): at += 1
        s = at
        while not d[at:at+1].isspace(): at += 1
        f.append(int(d[s:at]))
    return f[0], d[at+1:]
W, a = load(sys.argv[1]); _, b = load(sys.argv[2])
x0, y0, w, h = (int(v) for v in sys.argv[3:7])
n = 0
for y in range(y0, y0 + h):
    o = (y * W + x0) * 3
    if a[o:o + w * 3] != b[o:o + w * 3]:
        for x in range(w):
            if a[o + x*3:o + x*3 + 3] != b[o + x*3:o + x*3 + 3]:
                n += 1
print(n)
PY
}
share() { # <serial> -> share of the desktop task
    python3 tools/menualive/check.py table "$1" 2>/dev/null | awk '/name=desktop /{ sub(/.*share=/, ""); s += $0 } END { printf "%.1f", s }'
}
laststat() { grep -a '^wpe: stat ' "$1" | tail -n 1; }

d() { diffpix "$TMPD/$1/o/a0.ppm" "$TMPD/$1/o/a2.ppm" $REGION; }
dmax() {
    local best=0 v p
    for p in "a0 a2" "a0 a1" "a1 a2"; do
        set -- "$1" $p
        v=$(diffpix "$TMPD/$1/o/$2.ppm" "$TMPD/$1/o/$3.ppm" $REGION)
        [ "$v" -gt "$best" ] && best=$v
    done
    echo "$best"
}
for a in base stars covered battery waves video; do
    [ -s "$TMPD/$a/o/a2.ppm" ] || { bad "$a: no pictures: $(tail -n 2 "$TMPD/$a/o.log" | tr '\n' ' ')"; }
done
[ "$fail" -eq 0 ] || { echo "WPE: $pass passed, $fail failed"; exit 1; }

db=$(d base); ds=$(d stars); dc=$(d covered); dq=$(d battery); dw=$(dmax waves); dv=$(dmax video)
echo "diffs in region [$REGION]: base=$db stars=$ds covered=$dc battery=$dq waves=$dw video=$dv"
[ "$db" -le 5 ] && ok "COUNTER-PROOF: the plain image desktop stays still ($db px)" || bad "plain image desktop changed by $db px"
[ "$ds" -ge 20 ] && ok "stars: the background changes over time ($ds px)" || bad "stars: only $ds px changed"
[ "$dc" -le 5 ] && ok "covered desktop: no change ($dc px)" || bad "covered desktop still animates ($dc px)"
[ "$dq" -le 5 ] && ok "battery pause: no change ($dq px)" || bad "battery pause still animates ($dq px)"
[ "$dw" -ge 10000 ] && ok "waves: the background changes ($dw px)" || bad "waves: only $dw px changed"
[ "$dv" -ge 5000 ] && ok "video: the background changes ($dv px)" || bad "video: only $dv px changed"
grep -aq '^wpe: reason 1' "$TMPD/covered/o/serial.txt" && ok "covered: reason 1 logged" || bad "covered: no 'wpe: reason 1'"
grep -aq '^wpe: reason 2' "$TMPD/battery/o/serial.txt" && ok "battery: reason 2 logged" || bad "battery: no 'wpe: reason 2'"
grep -aq 'wpe: video fail' "$TMPD/video/o/serial.txt" && bad "video: file did not open" || ok "video: file opened"
for a in covered battery; do
    fr=$(laststat "$TMPD/$a/o/serial.txt" | awk '{print $3}')
    [ "${fr:-x}" = 0 ] && ok "$a: 0 frames rendered while paused" || bad "$a: frames=${fr:-none} while paused"
done
sb=$(share "$TMPD/base/o/serial.txt"); ss=$(share "$TMPD/stars/o/serial.txt"); sw=$(share "$TMPD/waves/o/serial.txt"); sv=$(share "$TMPD/video/o/serial.txt")
echo "desktop task share (percent of a core): base=$sb stars=$ss waves=$sw video=$sv"
echo "last stat (frames fps permille reason): stars: $(laststat "$TMPD/stars/o/serial.txt" | cut -d' ' -f3-)  waves: $(laststat "$TMPD/waves/o/serial.txt" | cut -d' ' -f3-)  video: $(laststat "$TMPD/video/o/serial.txt" | cut -d' ' -f3-)"
extra=$(awk -v a="$ss" -v b="$sb" 'BEGIN{printf "%.1f", a-b}')
awk -v e="$extra" 'BEGIN{exit !(e < 3)}' && ok "stars: idle extra load $extra % of a core (limit 3 %)" || bad "stars: idle extra load $extra % (limit 3 %)"
pm=$(laststat "$TMPD/waves/o/serial.txt" | awk '{print $5}')
awk -v p="${pm:-9999}" 'BEGIN{exit !(p <= 60)}' && ok "waves: governor holds the cost at ${pm} permille (budget 30, limit 60)" || bad "waves: ${pm:-none} permille over the budget"
if [ -n "${WPE_OUT:-}" ]; then
    mkdir -p "$WPE_OUT"
    for a in base stars covered battery waves video; do cp "$TMPD/$a/o/serial.txt" "$WPE_OUT/$a.serial.txt"; cp "$TMPD/$a/o/a1.ppm" "$WPE_OUT/$a.a1.ppm" 2>/dev/null; done
fi
echo; echo "WPE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
