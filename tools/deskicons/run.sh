#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/deskicons/run.sh -- desktop icons on the scene tree (kernel/user/deskicons.fi + kernel/user/deskicons/*.fi).
#
#   /root/jarvis/bin/heavy bash tools/deskicons/run.sh
#
# The double click runs in `schnell an` mode: the monitor command pause of drive.py is ~0.5 s per command, which is longer than the 500 ms double-click window.
# Stick machine (tools/design/eh6.sh, 1280x800). The home has a Desktop folder: Projects/, notes.md, readme.txt.
#   probe boot: right click on the empty desktop, read the popup rows from the serial log
#   A  (scale 1): items (This PC, Recycle Bin, folders first, grid column-major), click selects, drag drops into the nearest cell,
#      rubber band selects all, context menu (9 rows), "New: Folder" creates + rename dialog, Delete moves to the bin, double click opens
#   B  (counter-proof): /etc/noicons -> no icon window, the icon cells show the plain wallpaper
#   Every boot carries a picture as /etc/wallpaper: where there is no icon, A must be pixel-identical to B (r2088: a second
#   painter for the icon window put the sign-in shading on the desktop; with the plain gradient nothing showed)
#   C  (scale 2): cell size and positions double, column wraps after 3 rows
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

printf 'hello\n' > "$TMPD/readme.txt"; printf 'x\n' > "$TMPD/notes.md"
HOMEX=""
for u in root justin; do
    HOMEX="$HOMEX /users/$u/ /users/$u/Desktop/ /users/$u/Desktop/readme.txt=$TMPD/readme.txt@0644 /users/$u/Desktop/notes.md=$TMPD/notes.md@0644 /users/$u/Desktop/Projects/"
done
export EH_HOME_EXTRA="$HOMEX"
WALLPAPER=assets/wallpaper-sea.jpg
printf 'x\n' > "$TMPD/noicons"

run_boot() { # <name> <drehbuch> [eh6 args...]
    local nm=$1 dreh=$2; shift 2
    mkdir -p "$TMPD/$nm"
    DESIGNBUILD="${BUILD_DIR:-$TMPD/$nm}/build" bash tools/design/eh6.sh "$TMPD/$nm/o" res=1280x800 accel=kvm tafel=nein \
        moreprogs="deskicons" xfile=/etc/wallpaper="$WALLPAPER" drehbuch="$dreh" "$@" > "$TMPD/$nm/o.log" 2>&1
}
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
    for x in range(x0, x0 + w):
        o = (y * W + x) * 3
        if a[o:o+3] != b[o:o+3]:
            n += 1
print(n)
PY
}
cell_diff() { # <a.ppm> <b.ppm> <col> <row>  (scale 1, medium: cell 80x100 at 8+80c, 8+100r)
    diffpix "$1" "$2" $((8 + 80 * $3)) $((8 + 100 * $4)) 80 100
}

cat > "$TMPD/probe.txt" <<EOT
warteauf 'deskicons: ready' || 150
warte 4
klick 470,57
warte 3
rklick 700,300
warte 4
foto 00-menu
EOT
cat > "$TMPD/b.txt" <<EOT
warteauf 'desktop: ready' || 150
warte 8
klick 470,57
warte 3
foto 00-start
EOT
cat > "$TMPD/c.txt" <<EOT
warteauf 'deskicons: ready' || 150
warte 6
foto 00-start
EOT

BUILD_DIR="$TMPD/shared" run_boot probe "$TMPD/probe.txt" &
run_boot b "$TMPD/b.txt" xfile=/etc/noicons="$TMPD/noicons" &
run_boot c "$TMPD/c.txt" uiscale=2 &
wait
SP="$TMPD/probe/o/serial.txt"
mline=$(grep -a -m1 '^deskicons: menu x=' "$SP")
rows=$(grep -a -m1 'menu: rows zh=' "$SP")
if [ -z "$mline" ] || [ -z "$rows" ]; then
    bad "probe: no menu line / rows line"
    echo "DESKICONS: $pass passed, $fail failed"; exit 1
fi
MX=$(echo "$mline" | sed -E 's/.* x=([0-9]+) y.*/\1/'); MY=$(echo "$mline" | sed -E 's/.* y=([0-9]+) w.*/\1/')
MW=$(echo "$mline" | sed -E 's/.* w=([0-9]+) h.*/\1/'); MH=$(echo "$mline" | sed -E 's/.* h=([0-9]+) n.*/\1/')
NR=$(echo "$mline" | sed -E 's/.* n=([0-9]+).*/\1/')
ZH=$(echo "$rows" | sed -E 's/.*zh=([0-9]+) ys=.*/\1/')
YS=$(echo "$rows" | sed -E 's/.*ys=//')
[ "$NR" = 9 ] && ok "context menu on the empty desktop has 9 rows" || bad "menu rows: $NR"
ROW5=$(( MY + $(echo "$YS" | cut -d, -f6) + ZH / 2 ))
ROWX=$(( MX + MW / 2 ))

cat > "$TMPD/a.txt" <<EOT
warteauf 'deskicons: ready' || 150
warte 4
klick 470,57
warte 3
foto 00-start
klick 48,258
warte 2
foto 01-select
klick 700,600
warte 2
halte 48,458
fahre 100,400
fahre 200,250
fahre 288,158
loslassen
warte 2
foto 02-dragged
halte 900,700
fahre 600,400
fahre 10,10
loslassen
warte 2
foto 03-band
rklick 700,300
warte 3
foto 04-menu
klick $ROWX,$ROW5
warte 3
foto 05-rename
taste ret
warte 3
foto 06-newfolder
klick 700,650
warte 2
klick 288,158
warte 2
taste delete
warte 4
foto 07-deleted
klick 48,58
warte 2
schnell an
doppel 48,58
schnell aus
warte 6
EOT
BUILD_DIR="$TMPD/shared" run_boot a "$TMPD/a.txt"
S="$TMPD/a/o/serial.txt"; SB="$TMPD/b/o/serial.txt"; SC="$TMPD/c/o/serial.txt"
if [ -n "${DESKICONS_OUT:-}" ]; then
    mkdir -p "$DESKICONS_OUT"
    for d in a b c probe; do mkdir -p "$DESKICONS_OUT/$d"; cp "$TMPD/$d/o/"*.ppm "$DESKICONS_OUT/$d/" 2>/dev/null; cp "$TMPD/$d/o/serial.txt" "$DESKICONS_OUT/$d/" 2>/dev/null; done
fi
if [ ! -s "$TMPD/a/o/07-deleted.ppm" ] || [ ! -s "$TMPD/b/o/00-start.ppm" ] || [ ! -s "$TMPD/c/o/00-start.ppm" ]; then
    bad "pictures missing: $(tail -n 3 "$TMPD/a/o.log" | tr '\n' ' ')"
    echo "DESKICONS: $pass passed, $fail failed"; exit 1
fi

item() { grep -a "^deskicons: item name=$1 " "$2" | head -1; }
for spec in "This PC:0:0" "Recycle Bin:0:1" "Projects:0:2" "notes.md:0:3" "readme.txt:0:4"; do
    IFS=: read -r nm c r <<<"$spec"
    l=$(item "$nm" "$S")
    echo "$l" | grep -q " col=$c row=$r " && ok "item '$nm' stands in cell $c,$r" || bad "item '$nm' not in cell $c,$r: [$l]"
done
grep -aq '^deskicons: ready .* items=5' "$S" && ok "5 icons: 2 defaults + 3 Desktop entries" || bad "no 'ready ... items=5'"

d=$(cell_diff "$TMPD/a/o/00-start.ppm" "$TMPD/b/o/00-start.ppm" 8 6)
[ "$d" -lt 200 ] && ok "empty cell 8,6: icon window wallpaper equals the desktop wallpaper ($d pixels differ)" || bad "wallpaper mismatch in an empty cell: $d pixels"
d=$(diffpix "$TMPD/a/o/00-start.ppm" "$TMPD/b/o/00-start.ppm" 560 300 160 200)
[ "$d" = 0 ] && ok "screen middle: the icon window shows the desktop wallpaper pixel for pixel" || bad "screen middle differs from the desktop wallpaper: $d of 32000 pixels"
others=$(grep -l '^import backdrop$' kernel/user/*.fi kernel/user/*/*.fi | grep -v -x -e kernel/user/glogin.fi -e kernel/user/lock.fi -e kernel/user/signin.fi | tr '\n' ' ')
[ -z "$others" ] && ok "the shaded sign-in backdrop is used by sign-in and lock screen only" || bad "backdrop (shaded) imported outside sign-in/lock: $others"
for r in 0 1 2 3 4; do
    d=$(cell_diff "$TMPD/a/o/00-start.ppm" "$TMPD/b/o/00-start.ppm" 0 $r)
    [ "$d" -gt 800 ] && ok "cell 0,$r: $d of 8000 pixels differ from the bare wallpaper" || bad "cell 0,$r only $d pixels differ from the bare wallpaper"
done
if grep -aq '^deskicons: ready' "$SB"; then bad "counter-proof: icon window started despite /etc/noicons"; else ok "counter-proof: no icon window with /etc/noicons"; fi

grep -aq '^deskicons: select n=1 first=Projects' "$S" && ok "click selects exactly Projects" || bad "no 'select n=1 first=Projects'"
d=$(cell_diff "$TMPD/a/o/00-start.ppm" "$TMPD/a/o/01-select.ppm" 0 2)
[ "$d" -gt 1500 ] && ok "selection highlight: $d pixels of the cell changed" || bad "selection highlight: only $d pixels changed"
grep -aq '^deskicons: select n=0' "$S" && ok "click on empty desktop clears the selection" || bad "no 'select n=0'"
grep -aq '^deskicons: drop name=readme.txt col=3 row=1' "$S" && ok "drag drops readme.txt into cell 3,1 (snapped)" || bad "no 'drop name=readme.txt col=3 row=1'"
d=$(cell_diff "$TMPD/a/o/00-start.ppm" "$TMPD/a/o/02-dragged.ppm" 3 1)
[ "$d" -gt 800 ] && ok "the dragged icon is painted in cell 3,1 ($d pixels)" || bad "cell 3,1 shows no icon ($d pixels)"
d=$(cell_diff "$TMPD/a/o/00-start.ppm" "$TMPD/a/o/02-dragged.ppm" 0 4)
[ "$d" -gt 800 ] && ok "the old cell 0,4 is empty again ($d pixels changed)" || bad "old cell 0,4 unchanged ($d)"
grep -aq '^deskicons: select n=5' "$S" && ok "rubber band selects all 5 icons" || bad "no 'select n=5' after the band"
d=$(diffpix "$TMPD/a/o/03-band.ppm" "$TMPD/a/o/04-menu.ppm" "$MX" "$MY" "$MW" "$MH")
[ "$d" -gt $((MW * MH / 3)) ] && ok "popup menu painted at $MX,$MY ${MW}x$MH ($d pixels)" || bad "popup menu not visible ($d pixels)"
grep -aq '^deskicons: new name=New folder' "$S" && ok "menu row 'New: Folder' created 'New folder'" || bad "no 'new name=New folder'"
grep -aq '^deskicons: item name=New folder ' "$S" && ok "the new folder shows up as an icon" || bad "no icon 'New folder'"
grep -aq '^deskicons: delete name=readme.txt' "$S" && ok "Delete key moved readme.txt to the bin" || bad "no 'delete name=readme.txt'"
last=$(grep -a '^deskicons: item name=' "$S" | tail -n 8 | grep -c 'readme.txt')
[ "$last" = 0 ] && ok "readme.txt gone from the icon list after delete" || bad "readme.txt still listed"
grep -aq '^deskicons: open name=This PC' "$S" && ok "double click opens This PC" || bad "no 'open name=This PC'"

l=$(item "notes.md" "$SC")
echo "$l" | grep -q " col=1 row=0 x=176 y=16 w=160 h=200" && ok "scale 2: notes.md in cell 1,0 at 176,16 (160x200)" || bad "scale 2 geometry: [$l]"
d=$(diffpix "$TMPD/b/o/00-start.ppm" "$TMPD/c/o/00-start.ppm" 16 16 160 200)
[ "$d" -gt 3000 ] && ok "scale 2: icon cell painted ($d pixels)" || bad "scale 2: icon cell not painted ($d pixels)"

echo "DESKICONS: $pass passed, $fail failed"
[ "$fail" = 0 ]
