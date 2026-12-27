#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Flat-surface cases of the surfacestate gate (sourced by run.sh): the Settings window at 100 % and 200 %, dark and light,
# accent d64045. Walks the states of a sidebar entry and of the search field and checks the pictures with flatcheck.py.
# Needs from run.sh: ROOT, TMPD, ACCENT, KEEP, ok(), bad().

FLAT_PARK="1800,1000"   # pointer parking spot: page content, away from the sidebar and the search field

flat_script() { # <file>
    cat > "$1" <<EOF2
warte 12
klickauf start
warte 3
klickauf start_Settings
warte 12
foto start
klickauf srecttaby
warte 3
fahre $FLAT_PARK
warte 2
foto rest
fahreauf srecttab39
warte 2
foto hover
fahreauf srecttaby
warte 2
foto selhover
halteauf srecttab39
warte 2
foto pressed
fahre $FLAT_PARK
loslassen
warte 2
foto rest2
fahreauf srectwdu
warte 2
foto sehover
klickauf srectwdu
warte 2
foto sefocus
EOF2
}

flat_run() { # <name> <scale> <mode> <tree>
    flat_script "$TMPD/$1.txt"
    ( cd "$4" && DESIGNBUILD="$TMPD/$1.build" /root/jarvis/bin/heavy bash tools/design/audit.sh "$TMPD/$1" accel=kvm uitrace=yes \
        halt=420 res=1920x1080 mode="$3" accent=$ACCENT uiscale="$2" drehbuch="$TMPD/$1.txt" > "$TMPD/$1.log" 2>&1 < /dev/null )
    [ -n "$KEEP" ] && { mkdir -p "$KEEP/$1"; cp "$TMPD/$1"/*.ppm "$TMPD/$1/serial.txt" "$KEEP/$1/" 2> /dev/null; }
    return 0
}

flat_verdict() { # <name> <scale> <mode> -> flatcheck output in $TMPD/<name>.check; returns its status
    python3 -I tools/surfacestate/flatcheck.py "$TMPD/$1" "$2" "$3" > "$TMPD/$1.check" 2>&1
}
