#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/ctxdismiss/run.sh -- a press OUTSIDE a popup menu dismisses it (kernel/ui/wm.fi popup_outside), a new right click opens the next one.
#
#   bash tools/ctxdismiss/run.sh
#
# Machine of the stick (tools/design/eh6.sh, 1280x800, QEMU PS/2 mouse; the pad path uses the same button edges in wm on_mouse_btn).
#   1. rklick on the bare desktop -> menu; left click elsewhere -> the menu is GONE (picture as before)
#   2. rklick -> menu; rklick ELSEWHERE -> the old menu is gone and a new one stands at the new place (closes and opens in one press)
#   3. five times: rklick, click outside -> five more menus, all closed again (no menu survives)
#   4. bare task bar: rklick -> menu, click outside -> gone, rklick again -> menu again (`taskbar: context empty` twice)
#   5. start menu: open, click outside -> closed (no regression of the existing dismissal)
#   6. Esc closes the menu, no ghost at 0,0; a focus change (start menu by the Windows key) closes the menu
#   7. jump list of one pinned icon open, right click on ANOTHER pinned icon: the old list closes and the new one opens in the
#      same press (two `taskbar: jumplist` lines with different cx, no stale picture of the first list afterwards)
# COUNTER-PROOF: this tree with `taskbar_ctx.close_open` switched off keeps the first jump list and never opens the second one;
# this tree with `wminput.popup_outside`, `uipopmenu.pressed_outside` and `uipopmenu.lost_focus` and `uipopmenu.step` switched off (mutant): the menu survives the outside click, no second menu ever opens.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/mutant.sh
ROOT=$(pwd)
TMPD=$(mktemp -d)
BT=$TMPD/base
B2=$TMPD/noclose-tree
cleanup() { git worktree remove --force "$BT" >/dev/null 2>&1; git worktree remove --force "$B2" >/dev/null 2>&1; rm -rf "$TMPD"; }
trap cleanup EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify"

{
cat <<'EOF'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 6
foto a0
rklick 900,250
warte 2
foto a1
klick 700,650
warte 2
foto a2
rklick 900,250
warte 2
foto a3
rklick 1000,450
warte 2
foto a4
klick 700,650
warte 2
foto a5
EOF
for n in 1 2 3 4 5; do
cat <<EOF
rklick 900,250
warte 2
foto m$n
klick 700,650
warte 2
foto c$n
EOF
done
cat <<'EOF'
rklick 700,790
warte 2
foto t1
klick 700,650
warte 2
foto t2
rklick 700,790
warte 2
foto t3
klick 700,650
warte 2
foto t4
klickauf start
warte 4
foto s1
klick 1000,450
warte 3
foto s2
rklick 900,250
warte 2
foto e1
taste esc
warte 2
foto e2
rklick 900,250
warte 2
foto f1
taste meta_l
warte 4
foto f2
klick 700,650
warte 2
foto j0
rklickauf pinexplorer
warte 3
foto j1
rklickauf pinterminal
warte 3
foto j2
klick 700,300
warte 2
foto j3
EOF
} > "$TMPD/dreh.txt"

run_tree() { # <tree> <out>
    ( cd "$1" && DESIGNBUILD="$2/build" bash tools/design/eh6.sh "$2/o" res=1280x800 accel=kvm tafel=nein progs="$PROGS" pins=terminal,explorer \
        drehbuch="$TMPD/dreh.txt" > "$2/o.log" 2>&1 )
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

mkdir -p "$TMPD/new" "$TMPD/old" "$TMPD/noclose"
mutant_tree "$BT" kernel/ui/wm/wminput.fi popup_outside "return" &&
    mutant_apply "$BT" kernel/user/fuiscene/uipopmenu.fi pressed_outside "return false" &&
    mutant_apply "$BT" kernel/user/fuiscene/uipopmenu.fi lost_focus "return false" &&
    mutant_apply "$BT" kernel/user/fuiscene/uipopmenu.fi step "return NONE" \
    || { echo "mutant tree failed"; exit 1; }
mutant_tree "$B2" kernel/user/taskbar_ctx.fi close_open "return" || { echo "mutant tree failed"; exit 1; }
run_tree "$ROOT" "$TMPD/new" &
run_tree "$BT" "$TMPD/old" &
run_tree "$B2" "$TMPD/noclose" &
wait
N=$TMPD/new/o; O=$TMPD/old/o
if [ ! -s "$N/s2.ppm" ] || [ ! -s "$O/s2.ppm" ]; then
    bad "no pictures: new=$(ls "$N" 2>/dev/null | wc -l) old=$(ls "$O" 2>/dev/null | wc -l) $(tail -n 3 "$TMPD/new/o.log" | tr '\n' ' ')"
    echo "CTXDISMISS: $pass passed, $fail failed"; exit 1
fi
if [ -n "${CTXDISMISS_OUT:-}" ]; then
    mkdir -p "$CTXDISMISS_OUT/new" "$CTXDISMISS_OUT/old"
    cp "$N"/*.ppm "$N/serial.txt" "$CTXDISMISS_OUT/new/" 2>/dev/null; cp "$O"/*.ppm "$O/serial.txt" "$CTXDISMISS_OUT/old/" 2>/dev/null
fi
# menu rectangles (desktop menu 167x124 at the click point) and the 'gone' threshold: the software pointer stays inside, so allow 400
D1="900 250 167 124"; D2="1000 450 167 124"
gone() { # <dir> <before> <after> <rect...> -> diff count between a state without menu and the one after dismissal
    local dir=$1 a=$2 b=$3; shift 3; diffpix "$dir/$a.ppm" "$dir/$b.ppm" "$@"; }
shows() { # <dir> <before> <menu> <rect...>
    local dir=$1 a=$2 b=$3; shift 3; diffpix "$dir/$a.ppm" "$dir/$b.ppm" "$@"; }

jump_field() { # <serial> <nth line, 1-based> <key: x|y|w|h|cx>
    grep -a 'taskbar: jumplist n=' "$1" | sed -n "${2}p" | sed -E "s/.* $3=([0-9]+).*/\\1/"
}

check_jump_switch() { # <dir> <label>
    local dir=$1 lab=$2 n x1 y1 w1 h1 cx1 cx2 d
    n=$(grep -ac 'taskbar: jumplist n=' "$dir/serial.txt")
    [ "$n" = 2 ] && ok "$lab: both jump lists opened ($n lines)" || { bad "$lab: jump list lines=$n (want 2)"; return; }
    cx1=$(jump_field "$dir/serial.txt" 1 cx); cx2=$(jump_field "$dir/serial.txt" 2 cx)
    [ "$cx1" != "$cx2" ] && ok "$lab: second list stands over the other icon (cx $cx1 -> $cx2)" || bad "$lab: same cx twice ($cx1)"
    x1=$(jump_field "$dir/serial.txt" 1 x); y1=$(jump_field "$dir/serial.txt" 1 y)
    w1=$(jump_field "$dir/serial.txt" 1 w); h1=$(jump_field "$dir/serial.txt" 1 h)
    d=$(shows "$dir" j0 j1 "$x1" "$y1" "$w1" "$h1")
    [ "$d" -gt 3000 ] && ok "$lab: first list is drawn ($d px)" || bad "$lab: first list not drawn ($d px)"
    d=$(gone "$dir" j0 j3 "$x1" "$y1" "$w1" "$h1")
    [ "$d" -le 400 ] && ok "$lab: no stale first list after the outside click ($d px)" || bad "$lab: stale first list ($d px)"
}

check_tree() { # <dir> <label> <expect: 1 = fixed tree, 0 = old tree>
    local dir=$1 lab=$2 fixed=$3 d
    d=$(shows "$dir" a0 a1 $D1)
    [ "$d" -gt 5000 ] && ok "$lab: right click shows the menu ($d px)" || bad "$lab: no menu after the right click ($d px)"
    d=$(gone "$dir" a0 a2 $D1)
    if [ "$fixed" = 1 ]; then
        [ "$d" -le 400 ] && ok "$lab: click outside closes the menu ($d px differ from before)" || bad "$lab: menu survived the outside click ($d px)"
    else
        [ "$d" -gt 5000 ] && ok "$lab: COUNTER-PROOF: the menu SURVIVES the outside click ($d px)" || bad "$lab: COUNTER-PROOF: menu gone even without the fix ($d px)"
    fi
    if [ "$fixed" = 1 ]; then
        d=$(gone "$dir" a0 a2 0 0 170 38)
        [ "$d" -le 600 ] && ok "$lab: no stale menu picture at the top left after the dismissal ($d px; pointer only)" || bad "$lab: stale menu picture at the top left ($d px)"
        d=$(shows "$dir" a2 a3 $D1)
        [ "$d" -gt 5000 ] && ok "$lab: second right click shows the menu again ($d px)" || bad "$lab: no second menu ($d px)"
        d=$(gone "$dir" a2 a4 $D1)
        [ "$d" -le 400 ] && ok "$lab: right click elsewhere closed the first menu ($d px)" || bad "$lab: first menu still there ($d px)"
        d=$(shows "$dir" a2 a4 $D2)
        [ "$d" -gt 5000 ] && ok "$lab: and opened the new one at the new place ($d px)" || bad "$lab: no new menu at the new place ($d px)"
        d=$(gone "$dir" a2 a5 $D2)
        [ "$d" -le 400 ] && ok "$lab: new menu closed by the outside click ($d px)" || bad "$lab: new menu survived ($d px)"
        local n
        for n in 1 2 3 4 5; do
            d=$(shows "$dir" a2 m$n $D1); e=$(gone "$dir" a2 c$n $D1)
            [ "$d" -gt 5000 ] && [ "$e" -le 400 ] && ok "$lab: repeat $n opened ($d px) and closed ($e px)" || bad "$lab: repeat $n open=$d closed=$e"
        done
        d=$(shows "$dir" c5 t1 400 730 600 70); e=$(gone "$dir" c5 t2 400 730 600 70)
        local tn; tn=$(grep -ac 'taskbar: context empty x=' "$dir/serial.txt")
        [ "$tn" = 2 ] && ok "$lab: bar menu opened twice ($tn lines) after an outside click in between" || bad "$lab: bar menu lines=$tn (want 2)"
        d=$(shows "$dir" a0 e1 $D1); e=$(gone "$dir" a0 e2 $D1); g=$(gone "$dir" a0 e2 0 0 167 124)
        [ "$d" -gt 5000 ] && [ "$e" -le 400 ] && ok "$lab: Esc closes the menu (open $d px, closed $e px)" || bad "$lab: Esc: open=$d closed=$e"
        [ "$g" -le 600 ] && ok "$lab: no ghost at 0,0 after Esc ($g px; pointer only)" || bad "$lab: ghost at 0,0 after Esc ($g px)"
        d=$(shows "$dir" a0 f1 $D1); e=$(gone "$dir" a0 f2 $D1)
        [ "$d" -gt 5000 ] && [ "$e" -le 400 ] && ok "$lab: a focus change (start menu by key) closes the menu (open $d px, closed $e px)" || bad "$lab: focus change: open=$d closed=$e"
        check_jump_switch "$dir" "$lab"
        d=$(gone "$dir" c5 s2 0 80 430 660)
        [ "$d" -le 800 ] && ok "$lab: start menu closed by the outside click ($d px)" || bad "$lab: start menu survived the outside click ($d px)"
    else
        local on; on=$(grep -ac 'desktop: context open' "$dir/serial.txt")
        [ "$on" = 1 ] && ok "$lab: COUNTER-PROOF: the menu opened only ONCE in the whole run ($on)" || bad "$lab: COUNTER-PROOF: $on menus opened (old tree should stay at 1)"
    fi
}
check_tree "$N" new 1
check_tree "$O" old 0
nj=$(grep -ac 'taskbar: jumplist n=' "$TMPD/noclose/o/serial.txt")
[ "$nj" -le 1 ] && ok "noclose: COUNTER-PROOF: without close_open the second jump list never opens ($nj line)" || bad "noclose: COUNTER-PROOF: $nj jump lists opened even without close_open"
n=$(grep -ac 'desktop: context open' "$N/serial.txt")
[ "$n" = 10 ] && ok "new: 10 desktop menus opened in the run (1 + 2 + 5 + Esc + focus)" || bad "new: expected 10 desktop menus, counted $n"
echo; echo "CTXDISMISS: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
