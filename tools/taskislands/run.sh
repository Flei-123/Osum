#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/taskislands/run.sh -- the floating task bar: an app island and a status island, wallpaper between them.
#
#   bash tools/taskislands/run.sh
#
# One boot of the stick machine (tools/design/eh6.sh, 1280x800) over a striped wallpaper, judged by check.py:
# island places, untouched wallpaper in the gap, glass inside the islands, calendar above the status island,
# right click in the gap reaches the desktop. COUNTER-PROOF: a kernel whose window panes are switched off
# paints the whole bar band again and must fail the gap check.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"

python3 -I - "$TMPD/stripes.png" <<'EOT'
import sys
from PIL import Image
img = Image.new("RGB", (1280, 800))
for x in range(1280):
    img.paste((200, 40, 40) if (x // 8) % 2 == 0 else (40, 40, 200), (x, 0, x + 1, 800))
img.save(sys.argv[1])
EOT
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

mkdir -p "$TMPD/mutant"
git ls-files -co --exclude-standard -z | grep -zv '^docs/shots' | tar --null -c -T - | tar -x -C "$TMPD/mutant"
sed -i '/^fn paned(/a\    if PANE_MAX != 0 {\n        return false\n    }' "$TMPD/mutant/kernel/ui/wm/wmpanes.fi"
boot "$TMPD/mutant" mutant
judge mutant gap-only > "$TMPD/mutant.judge"; rc=$?
cat "$TMPD/mutant.judge"
case $rc in
    1) ok "COUNTER-PROOF: without window panes the gap check fails" ;;
    0) bad "COUNTER-PROOF: without window panes the gap check still passes" ;;
    *) bad "COUNTER-PROOF: the mutant gave no picture"; tail -n 5 "$TMPD/mutant.log" ;;
esac
echo; echo "TASKISLANDS: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
