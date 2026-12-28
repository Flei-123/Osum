#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/explorerglass/run.sh -- the file manager looks like its design (r2172), and the faults seen on the HP (25.12.2026).
#
#   /root/jarvis/bin/heavy bash tools/explorerglass/run.sh
#
# Machine 1 (dark, 1920x1080, 100 %) holds the files of the design pictures (mkdata.py): start page and /users/tester/Documents
# are compared with design/*.png pixel by pixel (compare.py).
# Machine 2 (light, 150 %, German):
#  1. tab and address bar say "Start" on the start page and "Dokumente" in the folder (translated, and they follow)
#  2. Ctrl+L leads from the start page into a folder (shortcuts were bound to the list view, the path entry kept the start page)
#  3. the window does not reach under the taskbar
#  4. the panes of the folder view are glass, not black boxes (a literal colour 0 is opaque black)
# and in the sources: a colour token is never painted as a pixel (black magnifier and plus), the folder labels
# are read in one place only, a pointer change never spoils a blur cache, the page is painted by the style sheet alone.
# KEEP=<dir> keeps the screenshots and the comparison sheets; MODE=dark takes machine 2 dark; THEME_EXTRA=transparency=off shows
# the opaque fallback (same claims: nothing may turn black).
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

hits=$(grep -rnE '(fuib|hdraw|painter|render)\.' --include=*.fi kernel/user/explorer/page; grep -rnE '0x[0-9A-Fa-f]{6,8}\b' --include=*.fi kernel/user/explorer/page)
[ -z "$hits" ] && ok "the page paints nothing itself, its look stands in the style sheets" || bad "paint code or colours beside the sheets: $hits"

NEED=90
python3 -I tools/explorerglass/mkdata.py "$OUT/data" || { echo "FAILED: no test data"; exit 1; }

cat > "$OUT/design.txt" <<'DREH'
warteauf explorer: ready || 600
warteauf desktop: image || 120
# the stick of the second drive card is mounted while the window opens; the page follows by itself
warteauf explorer: places n=13 carrier=2 || 200
warte 6
foto start
taste ctrl-t
warte 4
klickauf fplace4
warte 14
klickauf ftabzeile8
warte 5
# the design has the pointer on this row
fahreauf ftabzeile5
warte 3
foto folder
DREH

# machine <name> <script> <eh6 words...>: one boot with the files of the design (KVM: emulated, a picture lags seconds behind the pointer)
machine() {
    local name=$1 script=$2; shift 2
    EH_SPECS="$OUT/data/specs" EH_INODES=4096 bash tools/design/eh6.sh "$OUT/$name" accel=kvm res=1920x1080 lang=de halt=400 tafel=nein \
        progs="desktop taskbar explorer launcher sh" xfile=/etc/wallpaper=assets/wallpapers/lake.jpg drehbuch="$script" "$@" > "$OUT/$name.log" 2>&1
    [ -s "$OUT/$name/serial.txt" ] || { echo "FAILED: no serial output"; tail -20 "$OUT/$name.log"; exit 1; }
}

echo "== design =="
# The clock of the pictures; the stick is the second drive card.
EH_QEMU_EXTRA="-rtc base=2026-12-25T21:45:00 -drive if=none,id=stick,file=$OUT/data/stick.img,format=raw -device usb-storage,bus=x0.0,drive=stick" \
    machine design "$OUT/design.txt" mode=dark accent=35b4ff extra="vfs nostart wigapp=/bin/explorer"
for picture in start folder; do
    share=$(python3 -I tools/explorerglass/compare.py "$OUT/design/$picture.ppm" "tools/explorerglass/design/$picture.png" "$OUT/sheet-$picture.png")
    [ "${share%%.*}" -ge "$NEED" ] 2>/dev/null && ok "$picture: $share of the window like the design" || bad "$picture: ${share:-no picture} of the window like the design, $NEED % needed"
done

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
klickauf ftabzeile7
warte 6
foto 03-details
taste f12
warte 2
DREH
# 1920x1080 on a 13 inch panel is what makes the machine pick 150 % (`uiscale=` only takes whole factors).
edid=$(python3 -I tools/fracscale/edid.py 293 165)
machine lauf "$OUT/dreh.txt" mode="${MODE:-light}" themeextra="${THEME_EXTRA:-}" extra="edid=$edid nostart wigapp=/bin/explorer"
S="$OUT/lauf/serial.txt"

echo "== start page =="
hat "$S" 'explorer: start quick=6' "six folders"
hat "$S" 'explorer: shown tab=Start crumbs=Start' "tab and address bar both say Start"
hat "$S" 'explorer: recent folder=Dokumente' "a recent file is listed under the translated folder, spelled out"

echo "== documents =="
hat "$S" 'explorer: shown tab=Dokumente crumbs=Dieser Computer/.*/Dokumente' "tab and address bar follow into the folder, translated"

echo "== panes =="
# one empty spot of the side pane and one of the file list, at this fixed window place and size
python3 -I -c '
import sys
from PIL import Image
shot = Image.open(sys.argv[1]).convert("RGB")
sys.exit(any(shot.getpixel(spot) == (0, 0, 0) for spot in ((300, 700), (700, 700))))
' "$OUT/lauf/02-documents.ppm" && ok "side pane and file list are not black boxes" || bad "a pane is painted black (see 02-documents.ppm)"

echo "== details =="
hat "$S" 'explorer: preview txt ' "the Details pane shows the text excerpt"

echo "== window =="
# the window server's own list (F12), screen pixels: layer 1 = app windows, layer 2 = the taskbar
bottom=$(sed -nE 's/.*wm: fen .* y=([0-9]+) w=[0-9]+ h=([0-9]+) lay=1 .*/\1+\2/p' "$S" | tail -1)
bar=$(sed -nE 's/.*wm: fen .* y=([0-9]+) w=[0-9]+ h=[0-9]+ lay=2 .*/\1/p' "$S" | tail -1)
[ -n "$bottom" ] && [ -n "$bar" ] && [ $((bottom)) -le "$bar" ] && ok "the window ends above the taskbar ($bottom, $bar)" || bad "window '$bottom', taskbar '$bar'"
summary_emit "$pass" "$fail"
