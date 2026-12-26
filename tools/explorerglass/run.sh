#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/explorerglass/run.sh -- the file manager on glass, and the faults seen on the HP (25.12.2026).
#
#   /root/jarvis/bin/heavy bash tools/explorerglass/run.sh
#
# One machine at 1920x1080, scale 150 %, German: start page, then /users/tester/Documents. Claims:
#  1. the start page is three tiles wide (it was two: the tile width was scaled twice)
#  2. tab and address bar say "Start" on the start page and "Dokumente" in the folder (translated, and they follow)
#  3. Ctrl+L leads from the start page into a folder (shortcuts were bound to the list view, the path entry kept the start page)
#  4. the window does not reach under the taskbar
#  5. the panes of the folder view are glass, not black boxes (a literal colour 0 is opaque black)
# and in the sources: a colour token is never painted as a pixel (black magnifier and plus), the folder labels
# are read in one place only, a pointer change never spoils a blur cache.
# The drive name needs a machine with mounts: tools/explorer3/run.sh.
# KEEP=<dir> keeps the screenshots; MODE=light takes them light; THEME_EXTRA=transparency=off shows the
# opaque fallback (same claims: nothing may turn black).
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
. tools/lib/summary.sh
summary_begin EXPLORERGLASS
if [ -n "${KEEP:-}" ]; then OUT=$KEEP; mkdir -p "$OUT"; trap summary_guard EXIT
else OUT=$(mktemp -d); trap 'summary_guard; rm -rf "$OUT"' EXIT; fi
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
hat() { grep -qaE "$2" "$1" 2>/dev/null && ok "$3" || bad "$3 -- missing: $2"; }

echo "== sources =="
hits=$(grep -rnE 'color_token\(style\.[A-Z_]+\) \|' --include=*.fi kernel lib)
[ -z "$hits" ] && ok "no colour token is painted as a pixel value" || bad "token used as colour: $hits"
hits=$(grep -rlE '"explorer\.place\.(docs|pics|downloads|desktop|music|videos)' --include=*.fi kernel | grep -v 'explorer/expnames.fi$')
[ -z "$hits" ] && ok "folder labels are read in expnames only" || bad "folder labels read elsewhere: $hits"

hits=$(grep -nE 'wmbase\.damage\(' kernel/ui/wm/wmcursor.fi)
[ -z "$hits" ] && ok "pointer damage leaves the blur caches alone" || bad "pointer damage spoils blur caches: $hits"

hits=$(grep -rnE 'style_set_(bg|fg)\(style\.style_new\(\), 0\)' --include=*.fi kernel lib)
[ -z "$hits" ] && ok "no style takes the literal colour 0 for 'nothing'" || bad "literal colour 0 in a style: $hits"

count=$(sed -nE 's/^const M_COUNT: u64 = ([0-9]+)$/\1/p' kernel/user/uitheme/thtokens.fi)
hits=$(grep -hE '^static mut (met|prb_met): ' kernel/user/uitheme/thtokens.fi kernel/user/uitheme/thprobe.fi | grep -vF "[u64; $count]")
[ -n "$count" ] && [ -z "$hits" ] && ok "every copy of the theme metrics holds all $count" || bad "metric array not sized M_COUNT=$count: $hits"


# The folder the machine navigates to and photographs: the test image has no home folders of its own.
mkdir -p "$OUT/home"
printf 'Quarterly notes\nSecond line\n' > "$OUT/home/note.txt"
home_files="/users/tester/Documents/ /users/tester/Documents/Projekte/ /var/ /var/recent/"
home_files="$home_files /users/tester/Documents/Bericht.txt=$OUT/home/note.txt@0644"
home_files="$home_files /users/tester/Documents/Liste.csv=$OUT/home/note.txt@0644"
# what the start page lists as recently used
printf '/users/tester/Documents/Bericht.txt\n/users/tester/Documents/Liste.csv\n' > "$OUT/home/recent.list"

# The image boots with a German layout while `tippe` sends US keys: `/` is Shift+7 there.
cat > "$OUT/dreh.txt" <<'DREH'
warteauf explorer: ready || 300
# the first frames with wallpaper and blur take seconds on a loaded host
warteauf desktop: image || 120
warte 12
foto 01-start
taste ctrl-l
warte 2
taste ctrl-a
taste shift-7
tippe users
taste shift-7
tippe tester
taste shift-7
tippe Documents
taste ret
warteauf explorer: shown tab=Dokumente || 60
warte 4
foto 02-documents
# choose the text file, then the Details toggle (physical pixels at this fixed size)
klick 600,385
warte 1
klick 1313,251
warte 6
foto 03-details
DREH
# 1920x1080 on a 13 inch panel is what makes the machine pick 150 % (`uiscale=` only takes whole factors).
edid=$(python3 -I tools/fracscale/edid.py 293 165)
EH_APPS_EXTRA="$home_files" bash tools/design/eh6.sh "$OUT/lauf" res=1920x1080 mode="${MODE:-dark}" themeextra="${THEME_EXTRA:-}" lang=de halt=400 tafel=nein \
    xfile=/etc/wallpaper=assets/wallpapers/lake.jpg xfile=/var/recent/explorer-files.list="$OUT/home/recent.list" \
    extra="edid=$edid nostart wigapp=/bin/explorer" drehbuch="$OUT/dreh.txt" > "$OUT/lauf.log" 2>&1
S="$OUT/lauf/serial.txt"
if [ ! -s "$S" ]; then echo "FAILED: no serial output"; tail -20 "$OUT/lauf.log"; exit 1; fi

echo "== start page =="
hat "$S" 'explorer: start quick=6 cols=3' "six folders, three tiles wide"
hat "$S" 'explorer: shown tab=Start crumbs=Start' "tab and address bar both say Start"
hat "$S" 'explorer: recent folder=Dokumente' "a recent file is listed under the translated folder, spelled out"

echo "== documents =="
hat "$S" 'explorer: shown tab=Dokumente crumbs=.*Zuhause/Dokumente' "tab and address bar follow into the folder, translated"

echo "== panes =="
# one empty spot of the side pane and one of the file list, at this fixed window place and size
python3 -I -c '
import sys
from PIL import Image
shot = Image.open(sys.argv[1]).convert("RGB")
sys.exit(any(shot.getpixel(spot) == (0, 0, 0) for spot in ((300, 700), (700, 700))))
' "$OUT/lauf/02-documents.ppm" && ok "side pane and file list are not black boxes" || bad "a pane is painted black (see 02-documents.ppm)"

echo "== details =="
hat "$S" 'explorer: preview txt ' "the Details toggle opens the pane with the text excerpt"

echo "== window =="
fit=$(grep -a 'wm: fit y=' "$S" | tail -1 | tr -d '\r')
if [ -n "$fit" ]; then
    y=$(printf '%s' "$fit" | sed 's/.*y=\([0-9]*\).*/\1/'); h=$(printf '%s' "$fit" | sed 's/.*h=\([0-9]*\).*/\1/')
    bottom=$(printf '%s' "$fit" | sed 's/.*bottom=\([0-9]*\).*/\1/')
    [ $((y + h)) -le "$bottom" ] && ok "moved above the taskbar (y=$y h=$h bottom=$bottom)" || bad "still under the taskbar: $fit"
else
    bad "the window was not moved although 860x580 at 150 % does not fit at y=70"
fi
summary_emit "$pass" "$fail"
