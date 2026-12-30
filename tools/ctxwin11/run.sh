#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/ctxwin11/run.sh -- right-click menus of the task bar at Windows 11 level.
#
#   bash tools/ctxwin11/run.sh            (CTXWIN11_OUT=<dir> keeps the pictures)
#
# One boot per scale (1 = 100 %, 2 = 200 %), 1280x800 / 2560x1600 is not needed: the menus scale with `uiscale`.
#   1. JUMP LIST of the pinned file manager (right click on its icon): `taskbar: jumplist n=7` = Recent title + 2 recent
#      folders (seeded in $HOME/config/recent/explorer.list) + Tasks title + 1 manifest task + launch row + unpin row; the menu is
#      centred over the icon (x + w/2 = cx); Down skips the Recent TITLE (row 0 does not change, row 1 gets the hover pill)
#   2. TRAY menus (right click): network n=3, clock n=1; sound n=3 and its first row picked by keyboard = mixer (w=18)
#      (the QEMU machine has no battery and no microphone field: those two menus are not in this gate)
# COUNTER-PROOF: this tree with the tray menus and the jump list sections switched off (mutant) has no tray menu line and
# a jump list with only 3 rows.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/mutant.sh
. tools/lib/summary.sh; summary_begin CTXWIN11
ROOT=$(pwd)
TMPD=$(mktemp -d)
BT=$TMPD/base
cleanup() { git worktree remove --force "$BT" >/dev/null 2>&1; rm -rf "$TMPD"; }
trap 'summary_guard; cleanup; summary_exit_status || exit 1' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer netview taskmgr nedit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"
printf '/data\n/etc\n' > "$TMPD/explorer.list"
export EH_HOME_EXTRA="/users/tester/config/recent/ /users/tester/config/recent/explorer.list=$TMPD/explorer.list@0644"

cat > "$TMPD/dreh.txt" <<'EOT'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 6
foto 00-bar
rklickauf pinexplorer
warte 3
foto 01-jump
taste down
warte 2
foto 02-jump-key
taste esc
warte 2
rklickauf netz
warte 3
foto 03-net
taste esc
warte 2
rklickauf uhr
warte 3
foto 04-clock
taste esc
warte 2
rklickauf ton
warte 3
foto 05-sound
taste down
taste ret
warte 8
foto 06-after
EOT

run_tree() { # <tree> <out> <uiscale>
    ( cd "$1" && DESIGNBUILD="$2/build" bash tools/design/eh6.sh "$2/o" res=1280x800 accel=kvm uiscale="$3" tafel=nein ton=ja \
        pins=explorer,terminal progs="$PROGS" drehbuch="$TMPD/dreh.txt" > "$2/o.log" 2>&1 )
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
    o = (y * W + x0) * 3
    if a[o:o + w * 3] != b[o:o + w * 3]:
        for x in range(w):
            if a[o + x*3:o + x*3 + 3] != b[o + x*3:o + x*3 + 3]:
                n += 1
print(n)
PY
}
field() { sed -E "s/.* $2=([0-9]+).*/\1/" <<< "$1"; }

mkdir -p "$TMPD/s1" "$TMPD/s2" "$TMPD/old"
mutant_tree "$BT" kernel/user/taskbar_ctx.fi open_tray "return false" || { echo "mutant tree failed"; exit 1; }
mutant_apply "$BT" kernel/user/jumplist.fi push_recent "return" || { echo "mutant 2 failed"; exit 1; }
mutant_apply "$BT" kernel/user/jumplist.fi push_tasks "return" || { echo "mutant 3 failed"; exit 1; }
run_tree "$ROOT" "$TMPD/s1" 1 &
run_tree "$ROOT" "$TMPD/s2" 2 &
run_tree "$BT" "$TMPD/old" 1 &
wait

check_scale() { # <dir> <label>
    local S="$1/o/serial.txt" L=$2 jl ml nl cl sl
    if [ ! -s "$1/o/06-after.ppm" ]; then
        bad "$L: no pictures: $(tail -n 3 "$1/o.log" | tr '\n' ' ')"; return
    fi
    jl=$(grep -a -m1 'taskbar: jumplist n=' "$S")
    if [ -z "$jl" ]; then bad "$L: no 'taskbar: jumplist' line"; return; fi
    local n x y w h cx
    n=$(field "$jl" n); x=$(field "$jl" x); y=$(field "$jl" y); w=$(field "$jl" w); h=$(field "$jl" h); cx=$(field "$jl" cx)
    [ "$n" = 7 ] && ok "$L: jump list has 7 rows (2 titles, 2 recent, 1 task, launch, unpin)" || bad "$L: jump list rows: $n"
    local mid=$((x + w / 2)) delta
    delta=$((mid - cx)); [ "$delta" -lt 0 ] && delta=$((-delta))
    [ "$delta" -le 2 ] && ok "$L: menu centred over the icon (middle $mid, icon $cx)" || bad "$L: menu middle $mid, icon middle $cx"
    local rows zh ys0 ys1 h0
    rows=$(grep -a 'menu: rows zh=' "$S" | head -n 1)
    zh=$(sed -E 's/.*zh=([0-9]+) ys=.*/\1/' <<< "$rows"); ys0=$(sed -E 's/.*ys=([0-9]+),.*/\1/' <<< "$rows")
    ys1=$(sed -E 's/.*ys=[0-9]+,([0-9]+),.*/\1/' <<< "$rows")
    local d0 d1
    # the title row is lower than an entry row; the focus ring of row 1 bleeds a few pixels up, so measure the upper 2/3 only
    h0=$(((ys1 - ys0) * 2 / 3))
    d0=$(diffpix "$1/o/01-jump.ppm" "$1/o/02-jump-key.ppm" "$x" $((y + ys0)) "$w" "$h0")
    d1=$(diffpix "$1/o/01-jump.ppm" "$1/o/02-jump-key.ppm" "$x" $((y + ys1)) "$w" "$zh")
    [ "$d0" -lt 20 ] && ok "$L: the Recent title does not react to the keyboard ($d0 pixels)" || bad "$L: the title row changed ($d0 pixels)"
    [ "$d1" -gt 100 ] && ok "$L: Down lands on the first entry (pill + focus ring, $d1 pixels)" || bad "$L: no hover on row 1 ($d1 pixels)"
    nl=$(grep -a -m1 'taskbar: context tray c=8 ' "$S"); cl=$(grep -a -m1 'taskbar: context tray c=11 ' "$S"); sl=$(grep -a -m1 'taskbar: context tray c=9 ' "$S")
    [ -n "$nl" ] && [ "$(field "$nl" n)" = 3 ] && ok "$L: network menu has 3 rows" || bad "$L: network menu: '$nl'"
    [ -n "$cl" ] && [ "$(field "$cl" n)" = 1 ] && ok "$L: clock menu has 1 row" || bad "$L: clock menu: '$cl'"
    [ -n "$sl" ] && [ "$(field "$sl" n)" = 3 ] && ok "$L: sound menu has 3 rows" || bad "$L: sound menu: '$sl'"
    grep -aq 'taskbar: context empty w=18' "$S" && ok "$L: sound row 0 (volume mixer) picked by keyboard" || bad "$L: no 'context empty w=18'"
    if [ -n "$nl" ]; then
        local nx ny nw nh
        nx=$(field "$nl" x); ny=$(field "$nl" y); nw=$(field "$nl" w); nh=$(field "$nl" h)
        d0=$(diffpix "$1/o/00-bar.ppm" "$1/o/03-net.ppm" "$nx" "$ny" "$nw" "$nh")
        [ "$d0" -gt $((nw * nh / 3)) ] && ok "$L: the network menu is in the picture ($d0 pixels)" || bad "$L: network menu not drawn ($d0 pixels)"
    fi
}
check_scale "$TMPD/s1" "100%"
check_scale "$TMPD/s2" "200%"
if [ -n "${CTXWIN11_OUT:-}" ]; then
    mkdir -p "$CTXWIN11_OUT"
    for s in s1 s2 old; do mkdir -p "$CTXWIN11_OUT/$s"; cp "$TMPD/$s"/o/*.ppm "$TMPD/$s/o/serial.txt" "$CTXWIN11_OUT/$s/" 2>/dev/null; done
fi
# COUNTER-PROOF
SO="$TMPD/old/o/serial.txt"
if [ ! -s "$SO" ]; then
    bad "COUNTER-PROOF: no serial log of the mutant"
else
    grep -aq 'taskbar: context tray c=' "$SO" && bad "COUNTER-PROOF: the mutant opens a tray menu" || ok "COUNTER-PROOF mutant: no tray menu"
    jn=$(grep -a -m1 'taskbar: jumplist n=' "$SO" | sed -E 's/.* n=([0-9]+).*/\1/')
    [ "${jn:-0}" -lt 7 ] && ok "COUNTER-PROOF mutant: jump list has only ${jn:-0} rows" || bad "COUNTER-PROOF: the mutant has $jn rows"
fi
summary_emit "$pass" "$fail" 14
