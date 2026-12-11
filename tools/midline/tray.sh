#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/midline/tray.sh -- the tray elements (language, speaker, network, battery, percent, clock) sit on ONE mid-line of the bar.
#
#   bash tools/midline/tray.sh        (start it through /root/jarvis/bin/heavy)
#
# Boots the stick machine at UI scale 1 and 2 and runs tools/midline/tray.py: the ink centre of every tray field is at most
# 1 px from the bar mid. COUNTER-PROOF: the same tree with the text baseline pushed down (cap height replaced by the font
# ascent plus 4, i.e. 2 px lower) is measured too and must be off by more than 1 px.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/mutant.sh
ROOT=$(pwd)
TMPD=$(mktemp -d)
BT=$TMPD/mutant
cleanup() { git worktree remove --force "$BT" >/dev/null 2>&1; rm -rf "$TMPD"; }
trap cleanup EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"
printf "warteauf 'taskbar: steht|taskbar: geom' || 120\nwarte 8\nfoto tray\n" > "$TMPD/dreh.txt"

boot() { # <tree> <name> <scale>
    mkdir -p "$TMPD/$2"
    ( cd "$1" && DESIGNBUILD="$TMPD/$2/build" bash tools/design/eh6.sh "$TMPD/$2/o" res=1280x800 accel=kvm tafel=nein uiscale="$3" \
        pins=terminal,explorer progs="$PROGS" drehbuch="$TMPD/dreh.txt" > "$TMPD/$2/o.log" 2>&1 )
}
measure() { # <name> -> prints the tray.py output, returns its exit code
    [ -s "$TMPD/$1/o/tray.ppm" ] || { echo "no picture"; return 2; }
    python3 -I tools/midline/tray.py "$TMPD/$1/o/tray.ppm" "$TMPD/$1/o/serial.txt"
}

mutant_tree "$BT" kernel/user/taskbar/paint/tbpfield.fi paint_text "tbbase.cap = tbbase.asc + 4" || { echo "mutant tree failed"; exit 1; }
boot "$ROOT" s1 1 &
boot "$ROOT" s2 2 &
boot "$BT" old1 1 &
wait
for n in s1 s2; do
    out=$(measure "$n"); rc=$?
    echo "$n: $(echo "$out" | tr '\n' ' ')"
    [ "$rc" = 0 ] && ok "scale ${n#s}: every tray element within 1 px of the bar mid" || bad "scale ${n#s}: $(echo "$out" | tail -n 1)"
done
out=$(measure old1); rc=$?
echo "old1: $(echo "$out" | tr '\n' ' ')"
[ "$rc" = 1 ] && ok "COUNTER-PROOF: a lowered baseline is off by more than 1 px" || bad "COUNTER-PROOF: a lowered baseline measured within tolerance (rc=$rc)"
echo; echo "MIDLINE-TRAY: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
