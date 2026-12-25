#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/explorerglass/run.sh -- the file manager on glass, and the faults seen on the HP (25.12.2026).
#
#   /root/jarvis/bin/heavy bash tools/explorerglass/run.sh
#
# One machine at 1920x1080, scale 150 %, German: start page, then /users/tester/Documents. Claims:
#  1. the start page is three tiles wide (it was two: the tile width was scaled twice)
#  2. tab and address bar say "Start" on the start page and "Dokumente" in the folder (translated, and they follow)
#  3. the drive has a name, its fill level is a note and not part of the name
#  4. the window does not reach under the taskbar
# and in the sources: a colour token is never painted as a pixel (black magnifier and plus), the folder labels
# are read in one place only.
# KEEP=<dir> keeps the screenshots; MODE=light takes them light.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
if [ -n "${KEEP:-}" ]; then OUT=$KEEP; mkdir -p "$OUT"; else OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
hat() { grep -qaE "$2" "$1" 2>/dev/null && ok "$3" || bad "$3 -- missing: $2"; }

echo "== sources =="
hits=$(grep -rnE 'color_token\(style\.[A-Z_]+\) \|' --include=*.fi kernel lib)
[ -z "$hits" ] && ok "no colour token is painted as a pixel value" || bad "token used as colour: $hits"
hits=$(grep -rlE '"explorer\.place\.(docs|pics|downloads|desktop|music|videos)' --include=*.fi kernel | grep -v 'explorer/expnames.fi$')
[ -z "$hits" ] && ok "folder labels are read in expnames only" || bad "folder labels read elsewhere: $hits"

command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "EXPLORERGLASS: machine part skipped, no qemu"; [ "$fail" -eq 0 ]; exit; }

cat > "$OUT/dreh.txt" <<'DREH'
warteauf explorer: shown tab=Start || 300
warte 8
foto 01-start
taste ctrl-l
warte 2
taste ctrl-a
tippe /users/tester/Documents
taste ret
warteauf explorer: shown tab=Dokumente || 60
warte 4
foto 02-documents
DREH
bash tools/design/capture.sh "$OUT/lauf" res=1920x1080 uiscale=150 mode="${MODE:-dark}" uitrace=yes lang=de halt=400 \
    extra='nostart wigapp=/bin/explorer' drehbuch="$OUT/dreh.txt" > "$OUT/lauf.log" 2>&1
S="$OUT/lauf/serial.txt"
if [ ! -s "$S" ]; then echo "FAILED: no serial output"; tail -20 "$OUT/lauf.log"; exit 1; fi

echo "== start page =="
hat "$S" 'explorer: start quick=6 cols=3' "six folders, three tiles wide"
hat "$S" 'explorer: shown tab=Start crumbs=Start' "tab and address bar both say Start"

echo "== documents =="
hat "$S" 'explorer: shown tab=Dokumente crumbs=[^/]+/[^/]*/?.*Dokumente' "tab and address bar follow into the folder, translated"

echo "== drive =="
line=$(grep -a 'explorer: drive i=' "$S" | tail -1 | tr -d '\r')
name=$(printf '%s' "$line" | sed -n 's/.* lbl=\(.*\) note=.*/\1/p')
[ -n "$name" ] && [ "$name" != "/" ] && [[ "$name" != *%* ]] \
    && ok "the drive is named '$name'" || bad "drive name '$name' ($line)"

echo "== window =="
fit=$(grep -a 'wm: fit y=' "$S" | tail -1 | tr -d '\r')
if [ -n "$fit" ]; then
    y=$(printf '%s' "$fit" | sed 's/.*y=\([0-9]*\).*/\1/'); h=$(printf '%s' "$fit" | sed 's/.*h=\([0-9]*\).*/\1/')
    bottom=$(printf '%s' "$fit" | sed 's/.*bottom=\([0-9]*\).*/\1/')
    [ $((y + h)) -le "$bottom" ] && ok "moved above the taskbar (y=$y h=$h bottom=$bottom)" || bad "still under the taskbar: $fit"
else
    bad "the window was not moved although 860x580 at 150 % does not fit at y=70"
fi
echo "EXPLORERGLASS: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
