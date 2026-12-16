#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
export FIRNLIB="$HERE/lib"
command -v qemu-system-x86_64 >/dev/null || { echo "BTSETTINGS: skipped, no qemu"; exit 0; }
T=$(mktemp -d)
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
cleanup() { for f in "$T"/*.pid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; done; rm -rf "$T"; }
trap cleanup EXIT
. tools/lib/firnenv.sh
export DESIGNBUILD="$T/build"
export AUDIT_TIMEOUT=${AUDIT_TIMEOUT:-600}
SCRIPT_COMMON=$'warte 12\nklick 24,780\nwarte 3\nklickauf start_Settings\nwarte 12\nwarteauf settings: nav route=settings://personalization page=0 || 90\nklickauf srecttabd\nwarteauf settings: nav route=settings://network || 60\nwarte 2\nklickauf srecttab31\nwarteauf settings: nav route=settings://network/bluetooth || 60\nwarte 4\nfoto bt-page\n'
printf '%s' "$SCRIPT_COMMON" > "$T/none.txt"
printf '%s' "$SCRIPT_COMMON" > "$T/full.txt"
cat >> "$T/full.txt" <<'EOF'
klickauf srectbtscan
warte 8
foto bt-scan1
klickauf srectbtscan
warte 8
foto bt-scan2
klickauf srectbtall
warte 3
foto bt-showall
klickauf srectbtpwr
warte 4
foto bt-off
klickauf srectbtpwr
warte 4
foto bt-on
EOF

printf '%s' "$SCRIPT_COMMON" > "$T/ble.txt"
cat >> "$T/ble.txt" <<'EOF'
klickauf srectbtscan
warte 8
foto bt-ble-list
klickauf srectbtconn0
warte 4
foto bt-ble-conn
klickauf srectbtdisc0
warte 4
foto bt-ble-disc
EOF

printf '%s' "$SCRIPT_COMMON" > "$T/pair.txt"
cat >> "$T/pair.txt" <<'EOF'
klickauf srectbtscan
warte 8
klickauf srectbtconn0
warte 12
foto bt-pair-bonded
klickauf srectbtdisc0
warte 4
foto bt-pair-disc
klickauf srectbtfgt0
warte 4
foto bt-pair-forgot
EOF

printf '%s' "$SCRIPT_COMMON" > "$T/crowd.txt"
cat >> "$T/crowd.txt" <<'EOF'
klickauf srectbtscan
warte 10
foto bt-crowd
EOF

printf '%s' "$SCRIPT_COMMON" > "$T/connfail.txt"
cat >> "$T/connfail.txt" <<'EOF'
klickauf srectbtscan
warte 8
klickauf srectbtconn0
warte 4
foto bt-connfail
EOF

printf '%s' "$SCRIPT_COMMON" > "$T/pairfail.txt"
cat >> "$T/pairfail.txt" <<'EOF'
klickauf srectbtscan
warte 8
klickauf srectbtconn0
warte 8
foto bt-pairfail
EOF

run_audit() {
    local lang_arg=${4:-}
    local n=$1 script=$2 extra=$3
    mkdir -p "$T/$n"
    AUDIT_PROC=1 AUDIT_QEMU_EXTRA="$extra" bash tools/design/audit.sh "$T/$n" accel=kvm fs=an uitrace=yes halt=${BT_HALT:-300} $lang_arg extra="usb usbpoll" drehbuch="$script" > "$T/$n.log" 2>&1
    tr -cd '\11\12\15\40-\176' < "$T/$n/serial.txt" > "$T/$n.klar"
}
chk() { grep -aq -- "$3" "$T/$1.klar" && ok "$1: $2" || bad "$1: $2 (missing: $3)"; }
nochk() { grep -aq -- "$3" "$T/$1.klar" && bad "$1: $2 (found: $3)" || ok "$1: $2"; }
count() { grep -ac -- "$2" "$1" 2>/dev/null; true; }

start_gadget() {
    local mode=${1:-normal}
    rm -f "$T/g.sock" "$T/g.gadget" "$T/g.unplug"
    : > "$T/g.trig"
    ( while [ ! -S "$T/g.sock" ]; do sleep 0.2; done
      exec python3 -I tools/usbredir/usbdev.py --sock "$T/g.sock" --profile btdongle --trigger "$T/g.trig" --unplug "$T/g.unplug" \
        --log "$T/g.gadget" --max-secs 900 --bt "$mode" ) &
    echo $! > "$T/g.pid"
}
stop_gadget() { kill "$(cat "$T/g.pid")" 2>/dev/null; wait "$(cat "$T/g.pid")" 2>/dev/null || true; }
XDEV="-device qemu-xhci,id=x0 -chardev socket,id=r0,path=$T/g.sock,server=on,wait=off -device usb-redir,chardev=r0"
want() { case " ${CASES:-full none de ble pair crowd connfail pairfail} " in *" $1 "*) return 0;; esac; return 1; }
CASES="$*"
if want full; then
start_gadget normal
run_audit full "$T/full.txt" "$XDEV"
stop_gadget
chk full "page opened" 'settings: bluetooth'
chk full "adapter bound" 'driver=btusb'
HINT=$(grep -an 't=Plug in a USB Bluetooth adapter' "$T/full.klar" | tail -n 1 | cut -d: -f1)
READY=$(grep -an 't=Ready' "$T/full.klar" | tail -n 1 | cut -d: -f1)
[ -z "$HINT" ] || [ "${READY:-0}" -gt "$HINT" ] && ok "full: no adapter hint after the adapter is ready" || bad "full: adapter hint still shown last"
chk full "power switch rect" 'settings: rect name=btpwr'
chk full "search button rect" 'settings: rect name=btscan'
chk full "status ready" 't=Ready'
SCANS=$(count "$T/g.gadget" 'command 0401')
[ "$SCANS" = 2 ] && ok "full: inquiry command sent once per search click ($SCANS)" || bad "full: expected 2 inquiry commands, got $SCANS"
chk full "show-all toggle rect" 'settings: rect name=btall'
chk full "device list shows extended name after show all" 't=.*Test Laptop'
chk full "found counter includes le devices" 'Devices found: 6'
chk full "le keyboard listed" 't=BLE Keyboard'
chk full "named le devices listed without show all" 't=Thermo'
chk full "ble connect button rect for keyboard (first row)" 'settings: rect name=btconn0'
nochk full "no pair button any more, one action per row" 'settings: rect name=btpair'
LEON=$(count "$T/g.gadget" 'command 200c params=0100')
LEOFF=$(count "$T/g.gadget" 'command 200c params=0000')
[ "$LEON" = 2 ] && [ "$LEOFF" -ge 1 ] && ok "full: le scan started per search click and stopped after the inquiry ($LEON/$LEOFF)" || bad "full: le scan enable/disable counts $LEON/$LEOFF"
chk full "power off text" 't=Bluetooth is off'
chk full "power back on" 'bt: inquiry done n=[0-9]'
grep -aq 'bt violations=0' "$T/g.gadget" && ok "full: model saw no malformed command" || bad "full: model violations"
grep -aiq 'panic\|exception\|#PF\|#GP\|#UD' "$T/full.klar" && bad "full: panic/exception in log" || ok "full: no panic/exception"
fi

if want ble; then
start_gadget normal
run_audit ble "$T/ble.txt" "$XDEV"
stop_gadget
chk ble "ble keyboard connect button shown" 'settings: rect name=btconn0'
grep -aq 'bt: command 200d' "$T/g.gadget" && ok "ble: LE Create Connection sent on Connect click" || bad "ble: no LE Create Connection command"
nochk ble "a link without a HID session is not shown as connected" 't=.*- Connected'
chk ble "disconnect button rect shown" 'settings: rect name=btdisc0'
grep -aq 'bt: command 0406' "$T/g.gadget" && ok "ble: HCI Disconnect sent on Disconnect click" || bad "ble: no HCI Disconnect command"
LAST_CONN=$(grep -an 'settings: rect name=btconn0' "$T/ble.klar" | tail -n 1 | cut -d: -f1)
LAST_DISC=$(grep -an 'settings: rect name=btdisc0' "$T/ble.klar" | tail -n 1 | cut -d: -f1)
[ "${LAST_CONN:-0}" -gt "${LAST_DISC:-0}" ] && ok "ble: Connect button returns after Disconnect" || bad "ble: Connect button did not return after Disconnect ($LAST_CONN vs $LAST_DISC)"
grep -aq 'bt violations=0' "$T/g.gadget" && ok "ble: model saw no malformed command" || bad "ble: model violations"
grep -aiq 'panic\|exception\|#PF\|#GP\|#UD' "$T/ble.klar" && bad "ble: panic/exception in log" || ok "ble: no panic/exception"
fi

if want pair; then
start_gadget hog
run_audit pair "$T/pair.txt" "$XDEV"
stop_gadget
chk pair "pairing bonded" 'bt: ble bonded'
chk pair "ble hid registered" 'bt: ble hid ready'
chk pair "my devices group shown" 't=My devices'
chk pair "connected state shown once the HID session is up" 't=.*- Connected'
chk pair "disconnect rect while connected" 'settings: rect name=btdisc0'
chk pair "forget rect shown for bonded device" 'settings: rect name=btfgt0'
grep -aq 'bt: command 0406' "$T/g.gadget" && ok "pair: Disconnect sent" || bad "pair: no Disconnect command"
LAST_CONN=$(grep -an 'settings: rect name=btconn0' "$T/pair.klar" | tail -n 1 | cut -d: -f1)
LAST_FGT=$(grep -an 'settings: rect name=btfgt0' "$T/pair.klar" | tail -n 1 | cut -d: -f1)
[ "${LAST_CONN:-0}" -gt "${LAST_FGT:-0}" ] && ok "pair: Connect button returns after Forget removes bond" || bad "pair: Connect button did not return after Forget ($LAST_CONN vs $LAST_FGT)"
grep -aq 'bt violations=0' "$T/g.gadget" && ok "pair: model saw no malformed command" || bad "pair: model violations"
grep -aiq 'panic\|exception\|#PF\|#GP\|#UD' "$T/pair.klar" && bad "pair: panic/exception in log" || ok "pair: no panic/exception"
fi

if want crowd; then
# 70 nameless phones fill the table before the named mouse is heard; the page must list it and count only what it shows.
start_gadget lecrowd
run_audit crowd "$T/crowd.txt" "$XDEV"
stop_gadget
chk crowd "named mouse listed" 't=Test Mouse'
chk crowd "counter shows visible devices and the hidden nameless ones" 'Devices found: 1 (63 without a name hidden)'
nochk crowd "no 64-device counter" 'Devices found: 64'
grep -aq 'bt violations=0' "$T/g.gadget" && ok "crowd: model saw no malformed command" || bad "crowd: model violations"
grep -aiq 'panic\|exception\|#PF\|#GP\|#UD' "$T/crowd.klar" && bad "crowd: panic/exception in log" || ok "crowd: no panic/exception"
fi

if want connfail; then
start_gadget connfail
run_audit connfail "$T/connfail.txt" "$XDEV"
stop_gadget
grep -aq 'bt: command 200d' "$T/g.gadget" && ok "connfail: Connect attempted" || bad "connfail: no Connect command"
chk connfail "connect failure feedback shown" 't=Connection failed\.'
grep -aiq 'panic\|exception\|#PF\|#GP\|#UD' "$T/connfail.klar" && bad "connfail: panic/exception in log" || ok "connfail: no panic/exception"
fi

if want pairfail; then
start_gadget hogreject
run_audit pairfail "$T/pairfail.txt" "$XDEV"
stop_gadget
chk pairfail "pairing rejected by peripheral" 'bt: ble failed why=1'
chk pairfail "pairing failure feedback shown" 't=Pairing failed\.'
grep -aiq 'panic\|exception\|#PF\|#GP\|#UD' "$T/pairfail.klar" && bad "pairfail: panic/exception in log" || ok "pairfail: no panic/exception"
fi

if want none; then
run_audit none "$T/none.txt" ""
chk none "no adapter hint" 't=Plug in a USB Bluetooth adapter'
nochk none "no search button without adapter" 'settings: rect name=btscan'
nochk none "no power switch without adapter" 'settings: rect name=btpwr'
grep -aiq 'panic\|exception\|#PF\|#GP\|#UD' "$T/none.klar" && bad "none: panic/exception in log" || ok "none: no panic/exception"
fi

if want de; then
printf '%s' "${SCRIPT_COMMON//start_Settings/start_Einstellungen}" > "$T/de.txt"
printf 'klickauf srectbtscan\nwarte 8\nfoto bt-de\n' >> "$T/de.txt"
start_gadget normal
run_audit de "$T/de.txt" "$XDEV" lang=de
stop_gadget
chk de "German note with umlauts" 't=Kopfh'
# "Verbinden"/"Trennen" used to sit in fixed English-sized boxes and broke onto two lines (h=46).
ONE_LINE_MAX_H=30
for b in btconn btdisc; do
    hs=$(grep -ao "rect name=$b[0-9]* x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]*" "$T/de.klar" | sed 's/.*h=//' | sort -n | tail -n 1)
    [ -n "$hs" ] && [ "$hs" -le "$ONE_LINE_MAX_H" ] && ok "de: $b buttons on one line (h=$hs)" || bad "de: $b buttons not on one line (h=${hs:-none})"
done
UM=(
  "Kopfhörer, Mäuse, Tastaturen und andere Funkgeräte verbinden."
  "Nach Geräten suchen"
)
sed 's/wm: hold//' "$T/de/serial.txt" > "$T/de/serial-nohold.txt"
for u in "${UM[@]}"; do
    out=$(UMLAUT_TITLE=34 python3 -I tools/look/umlaut.py "$T/de/serial-nohold.txt" "$T/de/bt-de.ppm" Einstellungen "$u" --ink 2>&1 | tail -n 1; exit ${PIPESTATUS[0]}) && ok "de: ink '$u'" || bad "de: ink '$u' ($out)"
done
fi

printf '\nBTSETTINGS: %d ok, %d fail\n' "$pass" "$fail"
if [ -n "${BTSETTINGS_KEEP:-}" ]; then
    mkdir -p "$BTSETTINGS_KEEP"
    cp "$T"/*.klar "$T"/*.log "$T"/g.gadget "$BTSETTINGS_KEEP"/ 2>/dev/null
    for d in full ble pair crowd connfail pairfail none de; do [ -d "$T/$d" ] && cp "$T/$d"/*.ppm "$BTSETTINGS_KEEP"/ 2>/dev/null && cp "$T/$d/serial.txt" "$BTSETTINGS_KEEP/$d.serial" 2>/dev/null; done
fi
[ "$fail" = 0 ]
