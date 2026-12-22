#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/aacorner/run.sh -- THE RIM OF A POPUP FOLLOWS THE ARC, WITH COVERAGE ALPHA.
#
#   bash tools/aacorner/run.sh
#
# the Boss's finding from the real Dell (OptiPlex 9020): the corners and the rim
# of the right-click menu (and of the other popups) are pixelated.
#
# CAUSE (measured, serial + pictures): the window server cuts every frameless
# window to the window radius (`wm.nodeco_radius`, 8 points in the osum
# shape) with coverage alpha -- but the CLIENTS painted something else under
# that cut:
#   * the menu (`wlib.paint_menu`) a SQUARE accent frame on the window edge --
#     the cut chewed the frame at the four corners: the rim ended in the air
#     and the arc itself had no rim at all;
#   * the tooltip and the toast (`barpop.fi`) a plate and a ring with the
#     BUTTON radius (8) -- two different circles: a dark fringe between the
#     ring and the fill, rim pixels the server removed.
# FIX: the window is painted in the rim colour, the fill is a rounded plate one
# point inside (radius - 1); client radius = server radius (`wlibc.win_round`).
#
# The control panel (Win+A, `qs.fi`) had the same fault in another dress: a
# full-size `fuiscene.card` (panel radius 10 points, scaled, plus its own rim and
# shadow) inside the server cut (window radius, not scaled) -- two concentric
# arcs per corner with the window colour between them. It now builds into
# `fuiscene.window_plate` (`uisurface.paint_window_on`, the server radius).
# The context menu (`uipopmenu`, its own L_MENU window) painted `fuiapp.panel`
# (radius 8 points, scaled, plus an inner shadow) on the whole window: the same
# double arc at scale 2; `fspop.paint_plate` now uses the window plate there.
# COUNTER-PROOF `mut2` (scale 2, where the scaled radii differ most): the same
# scene with a taskbar built from the old lines (`fuiscene.card(root)` in
# `qs.fi`, `fuiapp.panel` in `fspop.fi`) must be RED on the panel and the menu
# corners.
#
# WHAT THIS MEASURES (tools/aacorner/aacorner.py, one line per surface):
#   For the menu, the tooltip, the toast, the OSD and the control panel, at scale 1 and 2: the corner squares
#   are compared with an ideal rounded corner (8x8 supersampling, rim 1 pixel,
#   pure colours taken from the straight edge): `bad` = pixels more than 12
#   levels off (dark fringe, rim ending in the air), `soft` = arc pixels that
#   carry coverage alpha (a staircase has none).
#   GATE: bad == 0 ... small, soft > 0 for every surface, and the COUNTER-PROOF
#   `--harden` (the same pictures with every edge snapped to a staircase) must be RED (bad >> gate).
#
# Every VM run (scale 1 dark, scale 2 light, strong transparency, the mutant)
# is a `heavy` job of its own.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
HEAVY=/root/jarvis/bin/heavy
BUILD=${AA_BUILD:-$TMPD/build}
export DESIGNBUILD="$BUILD"
export EH_MKFS_EXTRA="/proc/"
export OSUM_RTC="base=2026-10-11T11:00:00,clock=vm"
# `term` is here because the scene types "terminal": the four parallel runs would each build it into the shared directory.
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit term sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify"
SCENE="$ROOT/tools/aacorner/scene.txt"
OSD_W=232
OSD_H=56
GATE_BAD=${AA_GATE_BAD:-6}     # pixels off by more than 12 levels, per surface
GATE_OLD=${AA_GATE_OLD:-12}    # the counter-proof (same pictures, edges hardened to a staircase) must have at least this many (sum over surfaces)

# 1. build once (the four runs share the kernel and the programs)
$HEAVY bash tools/design/eh6.sh "$TMPD/o0" res=1280x800 accel=kvm nurbau=ja extra=vfs progs="$PROGS" > "$TMPD/build.log" 2>&1 \
    || { echo "build failed"; tail -5 "$TMPD/build.log"; exit 1; }

# the mutant: the same build with a taskbar whose control panel and menu use the old full-window plates
mutate() {  # file old new
    grep -qF "$2" "$1" || { echo "mutant: the fix line '$2' is gone from $1"; return 1; }
    sed -i "s/$2/$3/" "$1"
}
build_mutant() {
    local m=$TMPD/mut
    mkdir -p "$m/kernel" && cp -a kernel/user "$m/kernel/user" && ln -s "$ROOT/lib" "$m/lib" || return 1
    mutate "$m/kernel/user/qs.fi" 'fuiscene.window_plate(root)' 'fuiscene.card(root)' || return 1
    mutate "$m/kernel/user/fuiscene/fspop.fi" 'if fsplate.fills_window(x, y, w, h) {' 'if false {' || return 1
    cp -a "$BUILD" "$BUILD-mut" || return 1
    (cd "$m" && . "$ROOT/tools/lib/firnenv.sh" \
        && "$FIRNC" --profile=app -c kernel/user/taskbar.fi -o "$m/taskbar.o" \
        && ld -T "$ROOT/kernel/user/user.ld" --defsym=USER_ENTRY=_F0.u_start -o "$BUILD-mut/taskbar.elf" "$m/taskbar.o" \
        && strip --strip-all "$BUILD-mut/taskbar.elf")
}
build_mutant > "$TMPD/mut.log" 2>&1 || { echo "mutant build failed"; tail -5 "$TMPD/mut.log"; exit 1; }

# 2. the runs, each its own heavy job
run_one() {  # name scale mode extra [build]
    DESIGNBUILD=${5:-$BUILD} $HEAVY bash tools/design/eh6.sh "$TMPD/$1" res=1280x800 accel=kvm uiscale=$2 mode=$3 \
        tafel=nein extra=vfs progs="$PROGS" drehbuch="$SCENE" themeextra="$4" > "$TMPD/$1.log" 2>&1
}
run_one new1 1 dark "" &
p1=$!
run_one new2 2 light "" &
p3=$!
# strong transparency = lowest window alpha: the translucent (alpha < 100) corner path must cut the same arc
run_one str1 1 dark "transparency=strong" &
p4=$!
run_one mut2 2 light "" "$BUILD-mut" &
p5=$!
wait $p1 $p3 $p4 $p5

# 3. measure
[ -n "${AA_OUT:-}" ] && { mkdir -p "$AA_OUT"; for r in new1 new2 str1 mut2; do mkdir -p "$AA_OUT/$r"; cp "$TMPD/$r"/*.ppm "$TMPD/$r/serial.txt" "$AA_OUT/$r/" 2>/dev/null; done; }
RADIUS=$(grep -E '^radius_window=' assets/shapes/osum.shape | head -1 | cut -d= -f2)
RADIUS=${RADIUS:-12}
# fields: name file regexp-for-rectangle corners
measure() {  # run name [--harden]
    local o=$TMPD/$1 s=$TMPD/$1/serial.txt line x y w h SC=${1: -1} H=${2:-}
    [ -s "$s" ] || { bad "$1: no serial"; return 1; }
    # tooltip over the clock (the one under the pointer when 01-tip is taken): `wlib: tip [HH:MM] x= y= w= h=`
    line=$(grep -aE 'wlib: tip \[[0-9]{2}:[0-9]{2}\]' "$s" | head -1)
    x=$(sed -E 's/.* x=([0-9]+).*/\1/' <<<"$line"); y=$(sed -E 's/.* y=([0-9]+).*/\1/' <<<"$line")
    w=$(sed -E 's/.* w=([0-9]+).*/\1/' <<<"$line"); h=$(sed -E 's/.* h=([0-9]+).*/\1/' <<<"$line")
    w=$(( (w + SC - 1) / SC * SC )); h=$(( (h + SC - 1) / SC * SC ))
    TIP=$(python3 -I tools/aacorner/aacorner.py "$o/01-tip.ppm" "$x" "$y" "$w" "$h" "$RADIUS" $H)
    # toast: `taskbar: toast [..] x= y= w= h=`; the left stripe is not the rim: top right corner only (the toast below it, and the shadow, cover the lower ones)
    line=$(grep -a 'taskbar: toast \[' "$s" | tail -1)
    x=$(sed -E 's/.* x=([0-9]+).*/\1/' <<<"$line"); y=$(sed -E 's/.* y=([0-9]+).*/\1/' <<<"$line")
    w=$(sed -E 's/.* w=([0-9]+).*/\1/' <<<"$line"); h=$(sed -E 's/.* h=([0-9]+).*/\1/' <<<"$line")
    w=$(( (w + SC - 1) / SC * SC )); h=$(( (h + SC - 1) / SC * SC ))
    TOAST=$(python3 -I tools/aacorner/aacorner.py "$o/03-toast.ppm" "$x" "$y" "$w" "$h" "$RADIUS" tr $H)
    # control panel (Win+A): `qs: open x= y= w= h=`, all four corners
    line=$(grep -aoE 'qs: open x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+' "$s" | tail -1)
    x=$(sed -E 's/.* x=([0-9]+).*/\1/' <<<"$line"); y=$(sed -E 's/.* y=([0-9]+).*/\1/' <<<"$line")
    w=$(sed -E 's/.* w=([0-9]+).*/\1/' <<<"$line"); h=$(sed -E 's/.* h=([0-9]+).*/\1/' <<<"$line")
    # on a short screen the panel is pushed to y=0: corners without ground above them are not judged
    local qs_corners=""
    [ "$y" -lt 3 ] && qs_corners=bl,br
    QS=$(python3 -I tools/aacorner/aacorner.py "$o/06-qs.ppm" "$x" "$y" "$w" "$h" "$RADIUS" $qs_corners $H)
    # context menu (`fuiscene/uipopmenu.fi`, a frameless L_MENU window without a shadow plate):
    # the `wlib: win` line right after its `menu: rows` report gives the window rectangle
    line=$(grep -a -A8 'menu: rows' "$s" | grep -a 'wlib: win id=' | tail -1)
    x=$(sed -E 's/.* x=([0-9]+) .*/\1/' <<<"$line"); y=$(sed -E 's/.* y=([0-9]+) .*/\1/' <<<"$line")
    w=$(sed -E 's/.* w=([0-9]+) .*/\1/' <<<"$line"); h=$(sed -E 's/.* h=([0-9]+) .*/\1/' <<<"$line")
    # a tooltip may overlap the lower corners of the menu: the upper ones are judged; the terminal's
    # lower edge can run along the menu's top row, so the ground comes from the frame before (no menu)
    MENU=$(python3 -I tools/aacorner/aacorner.py "$o/04-ctxmenu.ppm" "$x" "$y" "$w" "$h" "$RADIUS" tl,tr \
        --ground "$o/03-toast.ppm" $H)
    line=$(grep -a 'taskbar: osd x=' "$s" | tail -1)
    x=$(sed -E 's/.* x=([0-9]+).*/\1/' <<<"$line"); y=$(sed -E 's/.* y=([0-9]+).*/\1/' <<<"$line")
    osd_args=("$x" "$y" "$((OSD_W * SC))" "$((OSD_H * SC))" "$RADIUS")
    if [ -z "$H" ]; then
        OSD_FRAME=""
        for f in "$o"/osd-*.ppm; do
            OSD=$(python3 -I tools/aacorner/aacorner.py "$f" "${osd_args[@]}")
            OSD_FRAME=$f
            [ "$(field "$OSD" soft)" -gt 0 ] 2>/dev/null && break
        done
    else
        OSD=$(python3 -I tools/aacorner/aacorner.py "$OSD_FRAME" "${osd_args[@]}" $H)
    fi
    echo "$1$H osd   [$OSD]"
    echo "$1$H tip   [$TIP]"; echo "$1$H toast [$TOAST]"; echo "$1$H menu  [$MENU]"; echo "$1$H qs    [$QS]"
}
sumbad() { local t=0 v; for v in "$@"; do t=$((t + $(sed -E 's/.*bad=([0-9]+).*/\1/' <<<"$v"))); done; echo $t; }
field() { sed -E "s/.*$2=([0-9]+).*/\1/" <<<"$1"; }

for run in new1 new2 str1; do
    sc=${run: -1}
    measure $run; N_TIP=$TIP; N_TOAST=$TOAST; N_MENU=$MENU; N_OSD=$OSD; N_QS=$QS
    measure $run --harden; O_TIP=$TIP; O_TOAST=$TOAST; O_MENU=$MENU; O_OSD=$OSD; O_QS=$QS
    for k in TIP TOAST MENU OSD QS; do
        v=N_$k; v=${!v}
        b=$(field "$v" bad); s=$(field "$v" soft)
        [ "$b" -le "$GATE_BAD" ] && ok "$run $k: bad=$b <= $GATE_BAD" || bad "scale $sc $k: bad=$b > $GATE_BAD ($v)"
        [ "$s" -gt 0 ] && ok "$run $k: arc has coverage alpha (soft=$s)" || bad "scale $sc $k: arc is a staircase (soft=0)"
    done
    ob=$(sumbad "$O_TIP" "$O_TOAST" "$O_MENU" "$O_OSD" "$O_QS")
    [ "$ob" -ge "$GATE_OLD" ] && ok "$run counter-proof hardened edges: bad=$ob (>= $GATE_OLD, red as it must be)" \
        || bad "$run counter-proof hardened edges: only bad=$ob, the test does not see a staircase"
done
# the mutant (old full-window card / panel): the control panel and menu corners must be red
measure mut2
for k in QS MENU; do
    v=${!k}; mb=$(field "$v" bad)
    [ "$mb" -gt "$GATE_BAD" ] 2>/dev/null && ok "mut2 counter-proof old $k plate: bad=$mb (> $GATE_BAD, red as it must be)" \
        || bad "mut2 counter-proof old $k plate: only bad=$mb, the test does not see the double arc ($v)"
done
echo "AACORNER: $pass passed, $fail failed"
[ "$fail" = 0 ]
