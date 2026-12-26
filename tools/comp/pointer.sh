#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/comp/pointer.sh -- docs/COMPOSITOR.md stage S6d: THE MOUSE POINTER IN `wmd`.
#
#   bash tools/comp/pointer.sh        (start it through /root/jarvis/bin/heavy)
#
# Standard theme, `/bin/wmd` as the observer. The kernel publishes the arrow (shape, size, hot spot, position) in the window table
# header (words 10 / 11, `wmcursor.table_word`); wmd rasterises it with lib/cursor.fi, blends it over the picture it composed and judges
# the pixels. The pointer stands on the wallpaper, away from the bar and the file manager.
#
# Gates: wmd composed pointer pixels (`pointer=` in the cycle line); NOT ONE judged pixel differs; the PICTURE ALONE shows a dark arrow
# edge at the hot spot (no oracle involved: a judge that shares a bug with the oracle would not see a missing arrow).
# Counter-proof `nopointer=1`: the arrow area stays judged but is not composed, the judge MUST see differing pixels.
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

POINTER_X=1100
POINTER_Y=300
MIN_ARROW_PX=60
MIN_DARK_PX=20
cat > "$D/dreh.txt" <<DREH
warteauf 'launcher: ready' || 90
warte 25
klickauf start
warte 4
klickauf start_File Explorer
warte 14
fahre $POINTER_X,$POINTER_Y
warte 40
foto s
taste f12
warte 3
DREH
run() { # run <name> <extra words>
    bash tools/design/capture.sh "$D/$1" uitrace=yes accel=kvm drehbuch="$D/dreh.txt" \
        "extra=wigapp=/bin/wmd${WMDARGS:+,$WMDARGS} wighalt=150 $2" "progs=desktop taskbar settings launcher explorer edit sh echo ls cat theme wmd" \
        > "$D/$1.log" 2>&1
    grep -a "FEHLGESCHLAGEN" "$D/$1.log" | head -3
}
sumkv() { # sumkv <serial> <key>
    grep -a '^wmd: cycle ' "$1" | tr ' ' '\n' | awk -F= -v k="$2" '$1 == k { s += $2 } END { print s + 0 }'
}
maxkv() {
    grep -a '^wmd: cycle ' "$1" | tr ' ' '\n' | awk -F= -v k="$2" '$1 == k && $2 + 0 > m { m = $2 + 0 } END { print m + 0 }'
}

echo "== 1. the pointer composed in ring 3 =="
run ptr ""
S="$D/ptr/serial.txt"
grep -aq '^wmd: ready screen=' "$S" && ok "wmd found the screen and the window table page" || bad "wmd did not start"
N=$(grep -ac '^wmd: cycle ' "$S")
CS=$(sumkv "$S" compared); DS=$(sumkv "$S" differ); PX=$(maxkv "$S" pointer)
echo "        cycles=$N compared_sum=$CS differ_sum=$DS pointer_px_max=$PX"
[ "${N:-0}" -ge 5 ] && ok "$N stable cycles were judged" || bad "only ${N:-0} stable cycles"
[ "${PX:-0}" -ge "$MIN_ARROW_PX" ] && ok "wmd composed the arrow: $PX pixels in one cycle" || bad "the arrow was not composed ($PX pixels)"
[ "${CS:-0}" -gt 0 ] && [ "${DS:-1}" = 0 ] && ok "$CS pixels judged, $DS differ from the kernel's picture" || bad "differing pixels: ${DS:-?} of ${CS:-0}"
if [ -s "$D/ptr/s.ppm" ]; then
    python3 -I - "$D/ptr/s.ppm" $POINTER_X $POINTER_Y $MIN_DARK_PX <<'PY' && ok "the PICTURE shows a dark arrow edge at the hot spot" || bad "the picture shows no arrow at the hot spot"
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
x0, y0, need = int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
dark = sum(1 for y in range(y0 - 2, y0 + 24) for x in range(x0 - 2, x0 + 16) if sum(im.getpixel((x, y))) < 180)
print("        dark pixels around the hot spot: %d (need %d)" % (dark, need))
sys.exit(0 if dark >= need else 1)
PY
else
    bad "no picture"
fi

echo "== 2. counter-proof: nopointer -- the arrow is judged but not composed =="
WMDARGS="nopointer=1" run nop ""
S2="$D/nop/serial.txt"
DS2=$(sumkv "$S2" differ); PX2=$(sumkv "$S2" pointer)
echo "        differ_sum=$DS2 pointer_px_sum=$PX2"
[ "${PX2:-1}" = 0 ] && ok "nopointer: wmd composed no arrow pixel" || bad "nopointer: wmd composed $PX2 arrow pixels anyway"
[ "${DS2:-0}" -ge "$MIN_ARROW_PX" ] && ok "nopointer: the judge sees the missing arrow ($DS2 differing pixels)" || bad "nopointer: only ${DS2:-0} differing pixels, the arrow is not judged"

echo
echo "POINTER: $pass passed, $fail failed"
[ "$fail" = 0 ]
