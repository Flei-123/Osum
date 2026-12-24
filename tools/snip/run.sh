#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate of the snipping tool (/bin/snip, kernel/user/snip/).
# usage: tools/snip/run.sh [<out dir>]
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${1:-}" "$OUT"
mkdir -p "$OUT"
B=tools/alltag/build.sh
[ -e /dev/kvm ] && export OSUM_ACCEL=${OSUM_ACCEL:-kvm}
. tools/snip/lib.sh

command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "SNIP: skipped, no qemu"; exit 0; }
python3 -c "import PIL" 2>/dev/null || { echo "SNIP: skipped, no Pillow"; exit 0; }

PROGS="desktop taskbar launcher settings theme explorer snip sh echo ls cat"
SW=1280
SH=800
SHOT=/users/root/Pictures/Screenshots/Screenshot-1.png

echo "== 1. rules =="
if bash tools/snip/rules.sh; then ok "static rules"; else bad "static rules"; fi
mkdir -p "$OUT/mutrules" && cp -r kernel lib assets "$OUT/mutrules/" && mkdir -p "$OUT/mutrules/tools" \
    && cp -r tools/usbimg tools/store "$OUT/mutrules/tools/"
printf '    var path: [u8; 10] = "/bin/snip\\0"\n' >> "$OUT/mutrules/kernel/user/taskbar/tbpopup.fi"
if bash tools/snip/rules.sh "$OUT/mutrules" > "$OUT/mutrules.log" 2>&1; then
    bad "COUNTER-PROBE: a second launch path passes the rules"
else
    ok "COUNTER-PROBE: a second launch path turns the rules red"
fi

echo
echo "== 2. build =="
. tools/lib/firnenv.sh
if bash "$B" "$OUT/b0" script='echo ready;exit' progs="$PROGS" > "$OUT/build.log" 2>&1; then
    ok "kernel and programs built"
else
    bad "build failed"; tail -20 "$OUT/build.log"; exit 1
fi

echo
echo "== 3. Print key: full screen, file, clipboard, notification =="
run_keys "$OUT/print" "sendkey print" "warte 25"
S="$OUT/print/serial.txt"
has "$S" "hk: print" "driver latched the Print key"
has "$S" "snip: saved $SHOT x=0 y=0 w=$SW h=$SH" "full screen saved in Screenshots"
image_bit "$S"
has "$S" "snip: toast:" "notification posted"
has "$S" "snip: preview ready" "small preview after the capture"
has "$S" "snip: preview closed" "the preview goes away by itself"
guest_png "$OUT/print" "$SHOT"
G=$(cmp_png "$OUT/print.png" "$OUT/print/desktop.ppm" 0 0 $SW $SH)
num "PNG pixels equal to the screendump (promille)" "$G" ge 950
num "exactly one file for one key press" "$(grep -ac 'snip: saved' "$S")" eq 1

echo
echo "== 4. Win+Shift+S, drag a rectangle =="
drag_commands
run_keys "$OUT/drag" "${DRAG[@]}"
S="$OUT/drag/serial.txt"
has "$S" "hk: super+S" "driver latched Win+Shift+S"
has "$S" "snip: ready" "overlay is up"
has "$S" "snip: saved $SHOT" "PNG saved"
X=$(field "$S" x); Y=$(field "$S" y); W=$(field "$S" w); H=$(field "$S" h)
num "selection x" "$X" ge 650
num "selection width (about 200)" "$W" ge 150
num "selection width max" "$W" le 250
num "selection height (about 120)" "$H" ge 90
num "selection height max" "$H" le 150
guest_png "$OUT/drag" "$SHOT"
if [ -n "$W" ] && [ -n "$H" ]; then
    G=$(cmp_png "$OUT/drag.png" "$OUT/drag/desktop.ppm" "$X" "$Y" "$W" "$H")
    num "PNG pixels equal to the host crop (promille)" "$G" ge 900
    N=$(cmp_png "$OUT/drag.png" "$OUT/drag/desktop.ppm" 40 100 "$W" "$H")
    num "crop of another place must differ (counter-proof, promille)" "$N" lt 900
fi
image_bit "$S"

echo
echo "== 5. Esc cancels =="
run_keys "$OUT/esc" "sendkey meta_l-shift-s" "warte 14" "sendkey esc" "warte 10"
S="$OUT/esc/serial.txt"
has "$S" "snip: ready" "overlay is up"
has "$S" "snip: cancel" "Esc cancelled"
hasnt "$S" "snip: saved" "nothing saved after Esc"

echo
echo "== 6. toolbar: Window mode, Full button =="
toolbar_commands
run_keys "$OUT/bar" "${BAR[@]}"
S="$OUT/bar/serial.txt"
has "$S" "snip: mode 1" "Window button switched the mode"
has "$S" "snip: saved $SHOT x=0 y=0 w=$SW h=$SH" "Full button captured the whole screen"

echo
echo "== 7. command line: rectangle, bad rectangle =="
run_cli "$OUT/geo" "/bin/snip,-g,100,50,320,200,-o,/r.png"
has "$OUT/geo/serial.txt" "snip: saved /r.png x=100 y=50 w=320 h=200" "exactly the rectangle"
guest_png "$OUT/geo" /r.png
G=$(cmp_png "$OUT/geo.png" "$OUT/geo/desktop.ppm" 100 50 320 200)
num "region pixels equal to the host crop (promille)" "$G" ge 900
run_cli "$OUT/bad" "/bin/snip,-g,1200,50,320,200,-o,/bad.png"
has "$OUT/bad/serial.txt" "snip: bad region" "out-of-range region refused"
hasnt "$OUT/bad/serial.txt" "snip: saved" "nothing saved for the bad region"
echo
echo "== 8. editor: a pen stroke shows on screen and in the file =="
pen_commands "$OUT/edit.ppm"
EDIT_MONS=()
for c in "${PEN[@]}"; do EDIT_MONS+=("mon=$c"); done
run_cli "$OUT/edit" "/bin/snip,-e" kbd=yes warten=3 extra="wigapp=/bin/snip,-e wighalt=120" "${EDIT_MONS[@]}"
S="$OUT/edit/serial.txt"
has "$S" "snip: editor ready" "editor window opens"
has "$S" "snip: editor op 1" "the drag became one stroke"
num "red ink on screen (picture area)" "$(count_px "$OUT/edit.ppm" red 250 200 750 450)" ge 300
guest_png "$OUT/edit" "$SHOT"
num "red ink in the saved file" "$(count_px "$OUT/edit.png" red 0 0 $SW $SH)" ge 600
# The offscreen drawing must give the window its canvas back, or the editor paints into the picture.
num "no window chrome in the saved file (light pixels)" "$(count_px "$OUT/edit.png" light 0 0 $SW $SH)" le 2000

echo
echo "== 9. 2496x1664 at scale 2, and the line-clamp counter-probe =="
. tools/snip/hidpi.sh

echo
echo "== 10. finger drag, text with umlauts, Save as =="
. tools/snip/input.sh

echo
echo "== 11. pipette and pinned picture =="
. tools/snip/color_pin.sh

echo
echo "== SNIP: $pass green, $fail red =="
[ "$fail" -eq 0 ]
