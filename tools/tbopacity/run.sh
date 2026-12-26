#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/tbopacity/run.sh -- the task bar opacity (Settings > Personalisation > Taskbar): slider 0..100 % in "clear" mode.
#
#   bash tools/tbopacity/run.sh
#
# Four boots of the stick machine (tools/design/eh6.sh, 1280x800, bar at the bottom), /etc/theme.conf per boot:
#   clear100 `taskbar_clear=on taskbar_alpha=100`, clear50 (50), clear0 (0), glass0 `taskbar_clear=off taskbar_alpha=0` (strong glass).
# tools/tbopacity/measure.py gives the distance of an empty bar strip to the desktop strip above it:
#   1. clear100 is clearly visible (distance >= MIN_VISIBLE)
#   2. clear0 is see-through (distance <= MAX_CLEAR)
#   3. clear50 lies between the two (30 %..70 % of clear100)
#   4. COUNTER-PROOF glass0: the old glass bar at 0 % still shows (distance > clear0 + GLASS_MARGIN)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
MIN_VISIBLE=${MIN_VISIBLE:-12}
MAX_CLEAR=${MAX_CLEAR:-3}
GLASS_MARGIN=${GLASS_MARGIN:-8}
PROGS="desktop taskbar settings launcher explorer sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"

cat > "$TMPD/dreh.txt" <<EOT
warteauf 'taskbar: island 0' || 120
warte 8
foto bar
EOT

# A neutral grey wallpaper: the bar's glass has its own dark colour, which a dark wallpaper would hide.
python3 -I -c 'import sys; from PIL import Image; Image.new("RGB", (1280, 800), (150, 150, 150)).save(sys.argv[1])' "$TMPD/grey.png"

boot() { # <name> <theme lines, ;-separated>
    mkdir -p "$TMPD/$1"
    DESIGNBUILD="${TBOPACITY_BUILD:-$TMPD/build}" bash tools/design/eh6.sh "$TMPD/$1/o" res=1280x800 accel=kvm tafel=nein \
        pins=terminal,explorer progs="$PROGS" themeextra="$2" xfile="/etc/wallpaper=$TMPD/grey.png" drehbuch="$TMPD/dreh.txt" > "$TMPD/$1/o.log" 2>&1
}
dist() { # <name> -> distance or "none"
    local s="$TMPD/$1/o/serial.txt" g
    # r2179: the bar window is a transparent band; what has a surface is the app island inside it.
    g=$(grep -a 'taskbar: island 0 ' "$s" | tail -1 | grep -a -o ' x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]*' | tr -dc '0-9 ')
    [ -s "$TMPD/$1/o/bar.ppm" ] && [ -n "$g" ] || { echo none; return; }
    python3 -I tools/tbopacity/measure.py "$TMPD/$1/o/bar.ppm" $g
}

# The first boot builds the shared image; the others reuse it.
boot clear100 "transparency=strong;taskbar_clear=on;taskbar_alpha=100"
boot clear50  "transparency=strong;taskbar_clear=on;taskbar_alpha=50" &
boot clear0   "transparency=strong;taskbar_clear=on;taskbar_alpha=0" &
boot glass0   "transparency=strong;taskbar_clear=off;taskbar_alpha=0" &
wait
d100=$(dist clear100); d50=$(dist clear50); d0=$(dist clear0); dg=$(dist glass0)
echo "distances: clear100=$d100 clear50=$d50 clear0=$d0 glass0=$dg"
if [ "$d100" = none ] || [ "$d50" = none ] || [ "$d0" = none ] || [ "$dg" = none ]; then
    bad "a boot gave no picture or no 'taskbar: island' line"
    echo; echo "TBOPACITY: $pass passed, $fail failed"; exit 1
fi
cmp_ge() { python3 -I -c "import sys; sys.exit(0 if float(sys.argv[1]) >= float(sys.argv[2]) else 1)" "$1" "$2"; }
cmp_ge "$d100" "$MIN_VISIBLE" && ok "100 % clear is visible (distance $d100)" || bad "100 % clear distance $d100 < $MIN_VISIBLE"
cmp_ge "$MAX_CLEAR" "$d0" && ok "0 % clear is see-through (distance $d0)" || bad "0 % clear distance $d0 > $MAX_CLEAR"
lo=$(python3 -I -c "print(float('$d100')*0.3)"); hi=$(python3 -I -c "print(float('$d100')*0.7)")
if cmp_ge "$d50" "$lo" && cmp_ge "$hi" "$d50"; then ok "50 % clear lies between (distance $d50 in $lo..$hi)"; else bad "50 % clear distance $d50 outside $lo..$hi"; fi
need=$(python3 -I -c "print(float('$d0')+$GLASS_MARGIN)")
cmp_ge "$dg" "$need" && ok "COUNTER-PROOF: glass at 0 % still shows (distance $dg >= $need)" || bad "COUNTER-PROOF: glass at 0 % distance $dg < $need"
echo; echo "TBOPACITY: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
