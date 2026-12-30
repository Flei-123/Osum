#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/padtap/run.sh -- right click on the bare desktop with the mouse AND with a synthetic Surface touchpad.
#
#   bash tools/padtap/run.sh
#
# The guest runs the real desktop with the SAM driver on a fake EC (tools/padtap/ec_pad.py) that plays contact sequences
# one after another, each after the drehbuch's Escape of the step before (guest echo `key: ^[`). Menus are counted from the desktop's `desktop: context open` serial line.
#   run A (defaults, Win11): mouse right click (1), two-finger tap (2), bottom right corner press (3), one-finger tap: no menu (still 3)
#   run B (COUNTER-PROOF, /etc/touchpad.conf tap2=false): mouse (1), two-finger tap: no menu, corner press (2)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
TMPD=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer sh echo ls cat ps uname date mkdir rm cp mv grep head tail wc find chmod id whoami touch true false sleep kill sort uniq rmdir theme dhcp host ping netstat notify"

# Paced by the serial log, not by a clock: the drehbuch opens the mouse menu, then closes every menu it sees with Escape;
# ec_pad.py plays twotap, corner, onetap one after another, each one second after the drehbuch's next Escape.
cat > "$TMPD/dreh.txt" <<'DEOF'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 6
rklick 900,250
warte 3
taste esc
marke 'desktop: context open'
warteneu 'desktop: context open' || 14
warte 1
taste esc
marke 'desktop: context open'
warteneu 'desktop: context open' || 14
warte 1
taste esc
marke 'desktop: context open'
warteneu 'desktop: context open' || 14
warte 1
taste esc
taste meta_l
warte 5
tippe terminal
warte 3
taste ret
warte 12
fahretitel -1
warte 2
taste esc
warte 8
foto 00-end
DEOF
printf 'gestures=true\n' > "$TMPD/mouse.conf"
printf 'tap=true\ntap2=true\ndrag=true\ncorner=true\n' > "$TMPD/touchpad-on.conf"
printf 'tap=true\ntap2=false\ndrag=false\ncorner=true\n' > "$TMPD/touchpad-off.conf"

run_case() { # <name> <touchpad.conf>
    local name=$1 conf=$2 out="$TMPD/$1" sock="$TMPD/ec-$1.sock"
    mkdir -p "$out"
    python3 -I tools/padtap/ec_pad.py "$sock" "$out/o/serial.txt" twotap corner onetap idle taphold &
    local i=0
    while [ ! -S "$sock" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
    EH_ETC_EXTRA="/etc/mouse.conf=$TMPD/mouse.conf@0644 /etc/touchpad.conf=$conf@0644" \
    EH_QEMU_EXTRA="-chardev socket,id=ec,path=$sock,server=off -device pci-serial,chardev=ec" \
    DESIGNBUILD="$out/build" bash tools/design/eh6.sh "$out/o" res=1280x800 accel=kvm progs="$PROGS" extra="samsim hidgest keylog" \
        drehbuch="$TMPD/dreh.txt" > "$out/o.log" 2>&1
}
# PADTAP_CASES="on" runs only run A; PADTAP_KEEP=<dir> keeps the serial logs
CASES=${PADTAP_CASES:-"on off"}
for c in $CASES; do run_case "$c" "$TMPD/touchpad-$c.conf" & done
wait
if [ -n "${PADTAP_KEEP:-}" ]; then
    mkdir -p "$PADTAP_KEEP"
    for c in $CASES; do cp "$TMPD/$c/o/serial.txt" "$PADTAP_KEEP/serial-$c.txt" 2>/dev/null; done
fi

count() { grep -ac 'desktop: context open' "$TMPD/$1/o/serial.txt" 2>/dev/null; }
for c in $CASES; do
    [ -s "$TMPD/$c/o/serial.txt" ] || { bad "run $c: no serial log: $(tail -n 3 "$TMPD/$c/o.log" | tr '\n' ' ')"; }
    grep -aq 'sam.state 6' "$TMPD/$c/o/serial.txt" 2>/dev/null && ok "run $c: SAM touchpad up" || bad "run $c: SAM driver not up"
done
n=$(count on);  [ "$n" = 3 ] && ok "run A: mouse + two-finger tap + corner press opened 3 menus, one-finger tap none" || bad "run A: expected 3 menus, found $n"
if [[ " $CASES " == *" off "* ]]; then
n=$(count off); [ "$n" = 2 ] && ok "COUNTER-PROOF run B (tap2 off): mouse + corner only, 2 menus" || bad "run B: expected 2 menus, found $n"
fi
# Tap-and-hold on a title bar: the mouse parks on the title bar of the newest window (drehbuch `fahretitel`), then the
# fake pad taps, puts the finger down again, holds and slides. Every button release on a title bar logs `wm: abgelegt`.
# Run A: the tap is one release, the held slide a second one further right, and the window is not maximised (same width).
# Run B (drag=false): the held finger presses nothing, so at most the tap releases (0 seen so far: the tap itself did not
# reach the title bar there, cause not found; the check only proves that nothing is dragged).
drops() { grep -a 'wm: abgelegt' "$TMPD/$1/o/serial.txt" | sed -n "$2p" | sed -n "s/.* $3=\([0-9]*\).*/\1/p"; }
if [[ " $CASES " == *" on "* ]]; then
n=$(grep -ac 'wm: abgelegt' "$TMPD/on/o/serial.txt"); x1=$(drops on 1 x); x2=$(drops on '$' x); w1=$(drops on 1 w); w2=$(drops on '$' w)
[ "$n" -ge 2 ] && [ "${x2:-0}" -gt "${x1:-0}" ] && ok "run A: tap-and-hold on the title bar dragged the window (x $x1 -> $x2)" || bad "run A: no drag after tap-and-hold (releases=$n x $x1 -> $x2)"
[ -n "$w1" ] && [ "$w1" = "$w2" ] && ok "run A: the window was not maximised (width $w1)" || bad "run A: window width changed $w1 -> $w2 (maximised?)"
fi
if [[ " $CASES " == *" off "* ]]; then
n=$(grep -ac 'wm: abgelegt' "$TMPD/off/o/serial.txt")
[ "$n" -le 1 ] && ok "COUNTER-PROOF run B (drag off): the held finger dragged nothing ($n title-bar releases, only the tap may release)" || bad "run B: the held finger dragged the window ($n releases)"
fi
echo; echo "PADTAP: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
