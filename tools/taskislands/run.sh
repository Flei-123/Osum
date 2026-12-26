#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/taskislands/run.sh -- the floating task bar: an app island and a status island, wallpaper between them.
#
#   bash tools/taskislands/run.sh
#
# One boot of the stick machine (tools/design/eh6.sh, 1280x800) over a striped wallpaper, judged by check.py:
# island places, untouched wallpaper in the gap, glass inside the islands in the colour of the design, calendar
# above the status island, right click in the gap reaches the desktop. COUNTER-PROOF: a tree with window panes
# switched off and a grey tint must fail the gap check and the colour check. Fullscreen: fullscreen.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
. tools/taskislands/lib.sh
PROGS="desktop taskbar settings launcher explorer sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"

stripes "$TMPD/stripes.png" 1280 800
# Right clicks: beside the dock (desktop), on the dock's top padding (task bar); then a press on the clock.
cat > "$TMPD/dreh.txt" <<'EOT'
warteauf 'taskbar: island 1' || 120
warte 8
foto bar
rklick 300,745
warte 4
taste esc
warte 3
rklick 640,714
warte 4
taste esc
warte 3
klick 1197,745
warte 6
foto cal
EOT

boot() { # <tree> <name>
    (cd "$1" && DESIGNBUILD="$TMPD/build-$2" bash tools/design/eh6.sh "$TMPD/$2" res=1280x800 accel=kvm mode=dark tafel=nein \
        pins=terminal,explorer progs="$PROGS" tbextra="height=48;align=center;labels=never" \
        xfile="/etc/wallpaper=$TMPD/stripes.png" drehbuch="$TMPD/dreh.txt") > "$TMPD/$2.log" 2>&1
}
judge() { # <name> [gap-only]
    [ -s "$TMPD/$1/bar.ppm" ] && [ -s "$TMPD/$1/serial.txt" ] || return 2
    python3 -I tools/taskislands/check.py "$TMPD/$1/bar.ppm" "$TMPD/$1/serial.txt" "${@:2}"
}

boot "$ROOT" real
if judge real; then ok "floating islands"; else bad "floating islands (see lines above)"; tail -n 5 "$TMPD/real.log"; fi

mutant_tree "$TMPD/mutant"
sed -i '/^fn paned(/a\    if PANE_MAX != 0 {\n        return false\n    }' "$TMPD/mutant/kernel/ui/wm/wmpanes.fi"
sed -i 's/^\.dock { background: rgba(12, 20, 38, 0.56)/.dock { background: rgba(32, 34, 43, 0.82)/' \
    "$TMPD/mutant/kernel/user/fuiscene/page/dark.fss"
boot "$TMPD/mutant" mutant
counter() { # <check.py mode> <what>
    judge mutant "$1" > "$TMPD/mutant.judge"; rc=$?
    cat "$TMPD/mutant.judge"
    case $rc in
        1) ok "COUNTER-PROOF: $2 fails" ;;
        0) bad "COUNTER-PROOF: $2 still passes" ;;
        *) bad "COUNTER-PROOF: the mutant gave no picture"; tail -n 5 "$TMPD/mutant.log" ;;
    esac
}
counter gap-only "without window panes the gap check"
counter tint-only "with a grey island tint the colour check"
echo; echo "TASKISLANDS: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
