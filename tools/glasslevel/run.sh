#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/glasslevel/run.sh -- one glass setting, and every step of it is visible (README.md).
#   GLASSLEVEL_OUT=<dir> keeps the pictures.
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
OUT=${GLASSLEVEL_OUT:-$TMPD/out}
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { echo; echo "GLASSLEVEL: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit; }
PROGS="desktop taskbar settings launcher explorer sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"

RETIRED='blur|blur_tint|blur_noise|taskbar_alpha|window_alpha|glass_alpha'
found=$(grep -nE "store /etc/theme.conf ($RETIRED)\$" etc/settings.schema; grep -rnaE "\"(\\\\n)?($RETIRED)=?(\\\\0)?\"" kernel/user --include=*.fi | grep -vE 'kernel/user/themebook/|fuiscene/lookfile/lookwords.fi')  # lookwords: CSS function names, not conf keys
[ -z "$found" ] && ok "no second glass setting next to the level" || bad "a retired glass key is back: $found"

mkdir -p "$TMPD/same"
python3 -I -c 'import sys; [open(sys.argv[1] + "/" + n + ".ppm", "wb").write(b"P6\n1280 800\n255\n" + bytes(1280 * 800 * 3)) for n in ("subtle", "strong", "off", "again", "clear")]' "$TMPD/same"
if python3 -I tools/glasslevel/judge.py "$TMPD/same" 20 750 170 40 > "$TMPD/same.log"; then bad "counter-proof: equal pictures pass"; else ok "counter-proof: equal pictures are red"; fi

python3 -I tools/glasslevel/wallpaper.py "$TMPD/stripes.png" || finish
mkdir -p "$OUT"
DESIGNBUILD="${GLASSLEVEL_BUILD:-$TMPD/build}" bash tools/design/eh6.sh "$OUT" res=1280x800 accel=kvm tafel=nein mode=dark \
    pins=terminal,explorer progs="$PROGS" xfile="/etc/wallpaper=$TMPD/stripes.png" drehbuch="$PWD/tools/glasslevel/script.txt" \
    > "$TMPD/boot.log" 2>&1
island=$(grep -a 'taskbar: island 0 ' "$OUT/serial.txt" 2>/dev/null | tail -1 | grep -a -o ' x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]*' | tr -dc '0-9 ')
if [ -z "$island" ] || [ ! -s "$OUT/clear.ppm" ]; then
    bad "the boot gave no pictures"; tail -20 "$TMPD/boot.log"; finish
fi
# fr=0 with a button width: a decorated glass window.
insets=$(grep -a '^wm: fen ' "$OUT/serial.txt" | grep -a -o 'capw=[1-9][0-9]* fr=0 capr=[0-9]*' | grep -a -o 'capr=[0-9]*' | sort -u | tr '\n' ' ')
if [ "$insets" = "capr=0 " ]; then
    ok "glass windows: the caption buttons end at the window's edge"
else
    bad "glass windows: caption buttons inset (${insets:-no window list})"
fi
python3 -I tools/glasslevel/judge.py "$OUT" $island > "$TMPD/judge.log"
while read -r word text; do
    if [ "$word" = OK ]; then ok "$text"; else bad "$text"; fi
done < "$TMPD/judge.log"
[ -s "$TMPD/judge.log" ] || bad "the judge said nothing"
finish
