#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/taskislands/maximized.sh -- what the task bar does while a window is maximised (conf key "maximized").
#
#   /root/jarvis/bin/heavy bash tools/taskislands/maximized.sh        (KEEP=<dir> keeps pictures and serial logs)
#
# dock  (no key in taskbar.conf: the default): the islands melt into one slim bar, the window ends on it, the bar
#       takes clicks, and restoring, minimising or closing the window brings the islands back.
# hide  the window gets the whole screen; the pointer at the edge shows the islands above it without resizing it.
# cells docked, left aligned, at 100 / 150 / 200 % and on a side edge: equal symbols, buttons from the first to the
#       last pixel of the edge, a click in the very corner hits start and the clock.
# float read from the conf at boot: the window ends above the band.
# live  Settings: the choice switches the maximised window's bar at once, and auto-hide greys it.
# COUNTER-PROOF: a taskbar that keeps the floating reserve under maximised windows must fail the dock claims.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
. tools/taskislands/lib.sh
PROGS="desktop taskbar settings launcher explorer term sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"
stripes "$TMPD/stripes.png" 1280 800
stripes "$TMPD/stripes-hd.png" 1920 1080

# 1279,799 is the outermost pixel of the docked bar (the clock ends flush there), 1197,745 the floating clock.
cat > "$TMPD/dock.txt" <<'DREH'
warteauf 'taskbar: island 1' || 180
warte 8
fahre 640,300
warte 1
foto floating
taste meta_l-up
warteauf 'taskbar: shape dock=1000' || 30
warte 3
foto docked
klick 1279,799
warteauf 'calpop: open' || 20
warte 3
foto calendar
taste esc
warte 3
taste meta_l-down
warteauf 'taskbar: shape dock=0' || 30
warte 3
fahre 640,300
foto restored
marke taskbar: shape dock=
taste meta_l-up
warteneu taskbar: shape dock= || 30
warte 2
marke taskbar: shape dock=
taste meta_l-down
warteneu taskbar: shape dock= || 30
warte 2
taste meta_l-down
warte 5
foto minimised
DREH

cat > "$TMPD/close.txt" <<'DREH'
warteauf 'taskbar: island 1' || 180
warte 8
taste meta_l-up
warteauf 'taskbar: shape dock=1000' || 30
warte 3
tippe exit
taste ret
warteauf 'taskbar: shape dock=0' || 30
warte 3
foto closed
DREH

cat > "$TMPD/hide.txt" <<'DREH'
warteauf 'taskbar: island 1' || 180
warte 8
fahre 640,300
taste meta_l-up
warteauf 'taskbar: hide' || 30
warte 4
foto hidden
klick 1197,775
warte 4
fahre 640,300
warte 1
foto clicked
marke taskbar: show
fahre 640,799
warteneu taskbar: show || 30
warte 4
foto revealed
marke taskbar: hide
fahre 640,300
warteneu taskbar: hide || 30
warte 4
foto left
taste meta_l-down
warte 6
foto restored
DREH

cat > "$TMPD/float.txt" <<'DREH'
warteauf 'taskbar: island 1' || 180
warte 8
taste meta_l-up
warte 6
fahre 640,300
warte 1
foto maximised
DREH

# Settings floats (its serial lines reach the console only when it is the first app), a terminal opened from its pin
# is the maximised window, and alt-tab brings Settings back above it.
# In the open chooser the first arrow-down lands on "dock", the second on "float".
# The chooser is clicked at 432,270: until a page is rebuilt it is narrower than afterwards, and the rect reported
# at start belongs to that first layout. The rect of the auto-hide switch is used after a rebuild and is current.
cat > "$TMPD/live.txt" <<'DREH'
warteauf 'taskbar: island 1' || 180
warteauf 'settings: rect name=tbmax' || 180
warte 8
klick 664,745
warte 12
taste meta_l-up
warteauf 'taskbar: shape dock=1000' || 30
warte 3
taste alt-tab
warte 6
foto docked
klickauf srecttbmax
warte 3
taste down
taste down
taste ret
warteauf 'maximized=float' || 30
warteauf 'taskbar: shape dock=0' || 30
warte 5
foto switched
klickauf srecttbah
warteauf 'autohide=1' || 30
warte 5
foto greyed
DREH

# The docked cells on 1920x1080: the start corner and the clock corner are the outermost pixels of the edge.
cells_script() { # <name> <start corner> <clock corner>
    cat > "$TMPD/$1.txt" <<DREH
warteauf 'taskbar: island 1' || 180
warte 8 the first frames are painted after the island line and no log line marks them
taste meta_l-up
warteauf 'taskbar: shape dock=1000' || 30
warte 3 the dock fade and repaint end without a log line before the next step
fahre 960,540
warte 2
foto docked
klick $2
warteauf 'hits=start' || 20
warte 3 the dock fade and repaint end without a log line before the next step
foto start
taste esc
warte 3 the dock fade and repaint end without a log line before the next step
klick $3
warteauf 'calpop: open' || 20
warte 3 the dock fade and repaint end without a log line before the next step
foto calendar
DREH
}
cells_script cells-bottom 0,1079 1919,1079
cells_script cells-left 0,0 0,1079

boot() { # <tree> <name> <script> <conf keys> [app] [build] [screen]
    (cd "$1" && DESIGNBUILD="$TMPD/build-${6:-real}" bash tools/design/eh6.sh "$TMPD/$2" ${7:-res=1280x800} accel=kvm mode=dark \
        tafel=nein pins="${PINS:-terminal,explorer}" progs="$PROGS" tbextra="height=48;align=center$4" \
        xfile="/etc/wallpaper=$TMPD/stripes$([ -n "${7:-}" ] && echo -hd).png" \
        extra="nostart wigapp=${5:-/bin/term}${EDID:+ edid=$EDID}" drehbuch="$TMPD/$3.txt") \
        > "$TMPD/$2.log" 2>&1
}
# uiscale= only takes whole numbers: the monitor size in the EDID picks the percentage (like tools/fracscale).
cells() { # <tree> <name> <percent> <edge> <monitor width mm> <height mm> [build]
    # The terminal stays unpinned, so a running window's button is measured beside start and a pin.
    PINS=explorer EDID=$(python3 -I tools/fracscale/edid.py "$5" "$6") \
        boot "$1" "$2" "cells-$4" ";align=left;labels=never;edge=$4" /bin/term "${7:-real}" res=1920x1080
}
judge() { python3 -I tools/taskislands/maximized.py "$1" "$TMPD/$2"; }
claims() { # <mode> <name> <label>
    if [ ! -s "$TMPD/$2/serial.txt" ]; then bad "$3: the machine wrote nothing"; tail -n 15 "$TMPD/$2.log"; return; fi
    if judge "$1" "$2"; then ok "$3"; else bad "$3 (see lines above)"; fi
}

boot "$ROOT" dock dock ""
claims dock dock "dock is the default"
boot "$ROOT" close close ""
claims close close "closing the maximised window"
boot "$ROOT" hide hide ";maximized=hide"
claims hide hide "maximized=hide"
boot "$ROOT" float float ";maximized=float"
claims float float "maximized=float, read at boot"
boot "$ROOT" live live "" /bin/settings,page=20
claims live live "switched live in Settings"

for percent_mm in "100 488 275" "150 293 165" "200 250 140"; do
    read -r percent wmm hmm <<< "$percent_mm"
    cells "$ROOT" "cells$percent" "$percent" bottom "$wmm" "$hmm"
    if python3 -I tools/taskislands/cells.py "$TMPD/cells$percent" "$percent" bottom; then
        ok "docked cells at $percent %, bottom edge"
    else
        bad "docked cells at $percent %, bottom edge"
    fi
done
cells "$ROOT" cells-side 150 left 293 165
if python3 -I tools/taskislands/cells.py "$TMPD/cells-side" 150 left; then
    ok "docked cells at 150 %, left edge"
else
    bad "docked cells at 150 %, left edge"
fi

mutant_tree "$TMPD/mutant-inset"
sed -i 's/return tbshape.mix(float_margin() + float_pad(), 0)/return float_margin() + float_pad()/' \
    "$TMPD/mutant-inset/kernel/user/taskbar/tbisland.fi"
cells "$TMPD/mutant-inset" mutant-cells 100 bottom 488 275 mutant-inset
if [ ! -s "$TMPD/mutant-cells/docked.ppm" ]; then
    bad "COUNTER-PROOF: the inset mutant gave no picture"; tail -n 5 "$TMPD/mutant-cells.log"
elif python3 -I tools/taskislands/cells.py "$TMPD/mutant-cells" 100 bottom > "$TMPD/mutant-cells.judge"; then
    bad "COUNTER-PROOF: with the floating inset the cell check still passes"; cat "$TMPD/mutant-cells.judge"
else
    ok "COUNTER-PROOF: with the floating inset the cell check fails"
fi

mutant_tree "$TMPD/mutant"
sed -i 's/    return tbbase.thick$/    return reserve/' "$TMPD/mutant/kernel/user/taskbar/tbshape.fi"
boot "$TMPD/mutant" mutant dock "" /bin/term mutant
if [ ! -s "$TMPD/mutant/docked.ppm" ]; then
    bad "COUNTER-PROOF: the mutant gave no picture"; tail -n 5 "$TMPD/mutant.log"
elif judge dock mutant > "$TMPD/mutant.judge"; then
    bad "COUNTER-PROOF: with the floating reserve the gate still passes"; cat "$TMPD/mutant.judge"
else
    ok "COUNTER-PROOF: with the floating reserve the gate fails"
fi
if [ -n "${KEEP:-}" ]; then
    for name in dock close hide float live cells100 cells150 cells200 cells-side; do
        mkdir -p "$KEEP/$name"; cp "$TMPD/$name"/*.ppm "$TMPD/$name/serial.txt" "$TMPD/$name.log" "$KEEP/$name/" 2>/dev/null
    done
fi
echo; echo "MAXIMIZED: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
