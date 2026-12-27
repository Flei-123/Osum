#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/taskislands/maximized.sh -- what the task bar does while a window is maximised (conf key "maximized").
#
#   /root/jarvis/bin/heavy bash tools/taskislands/maximized.sh        (KEEP=<dir> keeps pictures and serial logs)
#
# dock  (no key in taskbar.conf: the default): the islands melt into one slim bar, the window ends on it, the bar
#       takes clicks, and restoring, minimising or closing the window brings the islands back.
# hide  the window gets the whole screen; the pointer at the edge shows the islands above it without resizing it.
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

# 1197,775 is the clock of the docked bar and 1197,745 that of the floating status island (see run.sh).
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
klick 1197,775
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

boot() { # <tree> <name> <script> <conf keys> [app]
    (cd "$1" && DESIGNBUILD="$TMPD/build-${6:-real}" bash tools/design/eh6.sh "$TMPD/$2" res=1280x800 accel=kvm mode=dark \
        tafel=nein pins=terminal,explorer progs="$PROGS" tbextra="height=48;align=center$4" \
        xfile="/etc/wallpaper=$TMPD/stripes.png" extra="nostart wigapp=${5:-/bin/term}" drehbuch="$TMPD/$3.txt") \
        > "$TMPD/$2.log" 2>&1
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
    for name in dock close hide float live; do
        mkdir -p "$KEEP/$name"; cp "$TMPD/$name"/*.ppm "$TMPD/$name/serial.txt" "$TMPD/$name.log" "$KEEP/$name/" 2>/dev/null
    done
fi
echo; echo "MAXIMIZED: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
