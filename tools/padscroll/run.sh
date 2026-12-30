#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/padscroll/run.sh -- two-finger scroll on a synthetic Surface touchpad reaches the pointer layer as scroll steps.
#
#   bash tools/padscroll/run.sh
#
# The guest runs the real desktop with the SAM driver on the fake EC of tools/padtap (ec_pad.py, scenario `twoscroll`:
# two fingers move down together). The words `inputdiag usbpoll` switch on the hid trace, so every scroll step the
# gesture machine hands to the pointer layer prints `hidev: scroll dx=.. dy=..` on the serial line.
#   run A (/etc/touchpad.conf scroll=true): scroll steps are seen
#   run B (COUNTER-PROOF, scroll=false, the state found on the Surface in r-touchpad 13.12.): no scroll step at all
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
TMPD=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer sh echo ls cat ps uname date mkdir rm cp mv grep head tail wc find chmod id whoami touch true false sleep kill sort uniq rmdir theme dhcp host ping netstat notify"

# ec_pad.py starts the scroll one second after the guest echoes the drehbuch's Escape (`key: ^[`).
cat > "$TMPD/dreh.txt" <<'DEOF'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 6
taste esc
warte 6
foto 00-end
DEOF
printf 'gestures=true\n' > "$TMPD/mouse.conf"
printf 'scroll=true\n' > "$TMPD/touchpad-on.conf"
printf 'scroll=false\n' > "$TMPD/touchpad-off.conf"

run_case() { # <name> <touchpad.conf>
    local name=$1 conf=$2 out="$TMPD/$1" sock="$TMPD/ec-$1.sock"
    mkdir -p "$out"
    python3 -I tools/padtap/ec_pad.py "$sock" "$out/o/serial.txt" twoscroll &
    local i=0
    while [ ! -S "$sock" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
    EH_ETC_EXTRA="/etc/mouse.conf=$TMPD/mouse.conf@0644 /etc/touchpad.conf=$conf@0644" \
    EH_QEMU_EXTRA="-chardev socket,id=ec,path=$sock,server=off -device pci-serial,chardev=ec" \
    DESIGNBUILD="$out/build" bash tools/design/eh6.sh "$out/o" res=1280x800 accel=kvm progs="$PROGS" \
        extra="samsim hidgest inputdiag usbpoll keylog" drehbuch="$TMPD/dreh.txt" > "$out/o.log" 2>&1
}
for c in on off; do run_case "$c" "$TMPD/touchpad-$c.conf" & done
wait
[ -n "${PADSCROLL_KEEP:-}" ] && { mkdir -p "$PADSCROLL_KEEP"; for c in on off; do cp "$TMPD/$c/o/serial.txt" "$PADSCROLL_KEEP/serial-$c.txt" 2>/dev/null; done; }

steps() { grep -ac 'hidev: scroll dx=' "$TMPD/$1/o/serial.txt" 2>/dev/null; }
for c in on off; do
    grep -aq 'sam.state 6' "$TMPD/$c/o/serial.txt" 2>/dev/null && ok "run $c: SAM touchpad up" || bad "run $c: SAM driver not up: $(tail -n 2 "$TMPD/$c/o.log" | tr '\n' ' ')"
    grep -aq 'key: ^\[' "$TMPD/$c/o/serial.txt" 2>/dev/null && ok "run $c: the Escape that starts the scroll was seen" || bad "run $c: no Escape echo, the scroll never started"
done
# /proc/inputdiag carries a `pad` line (gestures, scroll option, speed, scroll counters): a touchpad that is set to no
# two-finger scroll must be visible there, the `touch dev=` lines only cover touch screens.
for c in on off; do
    grep -aqE 'input: pad gest=[01] scroll=[01] speed=[0-9]+ on=[01] gscrl=[0-9]+ steps=[0-9]+ fingers=[0-9]+' "$TMPD/$c/o/serial.txt" 2>/dev/null \
        && ok "run $c: inputdiag has the pad line" || bad "run $c: no pad line in inputdiag"
done
n=$(steps on); [ "${n:-0}" -ge 1 ] && ok "run A (scroll on): two fingers moving down gave $n scroll steps" || bad "run A: expected scroll steps, found ${n:-0}"
n=$(steps off); [ "${n:-0}" = 0 ] && ok "COUNTER-PROOF run B (scroll off): no scroll step" || bad "run B: $n scroll steps although two-finger scroll is off"
echo; echo "PADSCROLL: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
