#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/comp/glass.sh -- docs/COMPOSITOR.md stage S6c: BLUR AND GLASS IN `wmd`.
#
#   bash tools/comp/glass.sh        (start it through /root/jarvis/bin/heavy)
#
# RED since the shell moved to glass windows (wmfrost): taskbar, menu and cards no longer take the blur path this gate
# judges, so its three blur checks find no window. The differ check still holds; glass windows are compared pixel for
# pixel by tools/gpudesk/replay.sh. Open: delete wmblur / wmd_blur with these checks, or give them a window.
#
# Standard theme, `/bin/wmd` as the observer; the file manager is open and the start menu lies over it (a backdrop with edges and text: a
# blur of a smooth wallpaper would be invisible). The taskbar, the desktop widget cards and the start menu are blur windows (backdrop blurred
# four times, tinted, grain; the panel gets a second glass blur; the plate is mixed over it with the glass key). The kernel publishes the
# parameters in the window table (header words 12 / 13, row word 11 bits 34 / 35 / 40..47, `wmblurpub.fi`); `wmd` reproduces the pixels from
# the backdrop it composed itself (`wmd_blur.fi`) and the judge compares them with the screen.
#
# `blurwin=1` switches the blur windows on (off by default: a frame with them costs 30 - 140 ms).
#
# Gates: wmd composed blur-window pixels (`blur=` in the cycle line); NOT ONE judged pixel differs; the PICTURE ALONE shows the grain of the
# taskbar (no oracle involved). Counter-proofs `noblur=1` (plain backdrop instead of the blurred one) and `noglass=1` (no plate mix): the
# pixels stay judged but are not reproduced, the judge MUST see differing pixels.
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d)
. tools/lib/summary.sh; summary_begin GLASS
trap 'summary_guard; rm -rf "$D"; summary_exit_status || exit 1' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

MIN_BLUR_PX=20000
MIN_COUNTER_DIFF=200
BAR_Y0=762
MIN_BAR_COLOURS=40
cat > "$D/dreh.txt" <<DREH
warteauf 'launcher: ready' || 90
warte 25
klickauf start
warte 4
klickauf start_File Explorer
warte 14
klickauf start
warte 12
foto s
taste f12
warte 3
DREH
run() { # run <name>
    bash tools/design/capture.sh "$D/$1" uitrace=yes accel=kvm drehbuch="$D/dreh.txt" \
        "extra=wigapp=/bin/wmd${WMDARGS:+,$WMDARGS} wighalt=150 ${2:-}" "progs=desktop taskbar settings launcher explorer edit sh echo ls cat theme wmd" \
        > "$D/$1.log" 2>&1
    grep -a "FEHLGESCHLAGEN" "$D/$1.log" | head -3
}
sumkv() { # sumkv <serial> <key>
    grep -a '^wmd: cycle ' "$1" | tr ' ' '\n' | awk -F= -v k="$2" '$1 == k { s += $2 } END { print s + 0 }'
}
maxkv() {
    grep -a '^wmd: cycle ' "$1" | tr ' ' '\n' | awk -F= -v k="$2" '$1 == k && $2 + 0 > m { m = $2 + 0 } END { print m + 0 }'
}

echo "== 1. blur and glass composed in ring 3 =="
WMDARGS="blurwin=1" run std
S="$D/std/serial.txt"
grep -aq '^wmd: ready screen=' "$S" && ok "wmd found the screen and the window table page" || bad "wmd did not start"
N=$(grep -ac '^wmd: cycle ' "$S")
CS=$(sumkv "$S" compared); DS=$(sumkv "$S" differ); BX=$(maxkv "$S" blur)
echo "        cycles=$N compared_sum=$CS differ_sum=$DS blur_px_max=$BX"
[ "${N:-0}" -ge 5 ] && ok "$N stable cycles were judged" || bad "only ${N:-0} stable cycles"
[ "${BX:-0}" -ge "$MIN_BLUR_PX" ] && ok "wmd composed blur windows: $BX pixels in one cycle" || bad "blur windows were not composed ($BX pixels)"
[ "${CS:-0}" -gt 0 ] && [ "${DS:-1}" = 0 ] && ok "$CS pixels judged, $DS differ from the kernel's picture" || bad "differing pixels: ${DS:-?} of ${CS:-0}"
if [ -s "$D/std/s.ppm" ]; then
    python3 -I - "$D/std/s.ppm" $BAR_Y0 $MIN_BAR_COLOURS <<'PY' && ok "the PICTURE shows the grain of the glass taskbar" || bad "the taskbar of the picture is flat"
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
y0, need = int(sys.argv[2]), int(sys.argv[3])
cols = {im.getpixel((x, y)) for y in range(y0, im.height) for x in range(0, im.width)}
print("        distinct colours in the taskbar strip: %d (need %d)" % (len(cols), need))
sys.exit(0 if len(cols) >= need else 1)
PY
else
    bad "no picture"
fi

for proof in noblur noglass; do
    echo "== counter-proof: $proof =="
    WMDARGS="blurwin=1,$proof=1" run "$proof"
    SP="$D/$proof/serial.txt"
    DP=$(sumkv "$SP" differ)
    echo "        differ_sum=$DP"
    [ "${DP:-0}" -ge "$MIN_COUNTER_DIFF" ] && ok "$proof: the judge sees the difference ($DP differing pixels)" || bad "$proof: only ${DP:-0} differing pixels, the blur windows are not judged"
done

summary_emit "$pass" "$fail" 0
