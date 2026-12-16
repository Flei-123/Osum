#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Surface Laptop 4: the PCH xHCI already held six devices (hub, three behind it, one on a root port,
# Bluetooth), so the boot stick was the seventh and attach_at() dropped it in alloc_dev() without a
# trace. Case "seven": hub + 3 HID + 2 storage behind it + a stick on a root port, all must bind.
# Case "overflow": 15 devices, the table (12) runs full and the diagnosis must name the step
# (f=15/<count> in /proc/usbsum, ATTACH-FAIL events listed before the poll events).
# Case "dongle": six table entries are taken (hub + five storage), then a dongle hub with a mouse on
# port 1 and a keyboard on port 2 lands on table indexes 7 and 8; both must attach, get a HID driver
# and a report slot in the high USB range (usb_slot).
# OLD_KERNEL=<img from before the 12-entry table> is the counter-proof for seven/overflow,
# OLD_HID_KERNEL=<img from before the 12 HID report slots> the one for dongle.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
export FIRNLIB="$HERE/lib"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null || { echo "USBFULL: skipped, no qemu"; exit 0; }
. tools/lib/firnenv.sh
bash tools/sync/build.sh "$T/bin" 0 sh sleep echo cat > "$T/b.txt" 2>&1 || { tail "$T/b.txt"; exit 1; }
KIMG="${1:-}"
if [ -z "$KIMG" ]; then
    ./tools/build-kernel.sh "$T/k.img" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; exit 1; }
    KIMG="$T/k.img"
fi
printf 'echo ==START==\nsleep 2\ncat /proc/usbsum\ncat /proc/hiddesc\necho ==ALIVE==\n' > "$T/s.sh"
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 8000 /bin/ /t/ /etc/ /proc/ \
    /bin/sh="$T/bin/sh.elf" /bin/sleep="$T/bin/sleep.elf" /bin/echo="$T/bin/echo.elf" /bin/cat="$T/bin/cat.elf" /t/s.sh="$T/s.sh" > "$T/mkfs.txt" 2>&1 || { tail "$T/mkfs.txt"; exit 1; }
dd if=/dev/zero of="$T/stick.img" bs=1M count=8 status=none
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm

# Hub children use the controller bus with a dotted port path (hub port 1 -> 1.N).
storage() { # port
    SN=$((SN+1))
    DEVS+=(-drive "file=$T/stick.img,format=raw,if=none,id=s$SN,snapshot=on" -device "usb-storage,bus=x0.0,port=$1,drive=s$SN")
}
devices_seven() {
    DEVS=(-device qemu-xhci,id=x0 -device usb-hub,bus=x0.0,id=h1,port=1
        -device usb-kbd,bus=x0.0,port=1.1 -device usb-mouse,bus=x0.0,port=1.2 -device usb-tablet,bus=x0.0,port=1.3)
    SN=0; storage 1.4; storage 1.5; storage 2
}
devices_overflow() {
    DEVS=(-device qemu-xhci,id=x0 -device usb-hub,bus=x0.0,id=h1,port=1)
    SN=0; local i
    for i in 1 2 3 4 5 6 7; do storage 1.$i; done
    storage 2
    DEVS+=(-device usb-hub,bus=x0.0,id=h2,port=3)
    for i in 1 2 3 4 5; do storage 3.$i; done
}

devices_dongle() {
    DEVS=(-device qemu-xhci,id=x0 -device usb-hub,bus=x0.0,id=h1,port=1)
    SN=0; local i
    for i in 1 2 3 4 5; do storage 1.$i; done
    DEVS+=(-device usb-hub,bus=x0.0,id=h2,port=2 -device usb-mouse,bus=x0.0,port=2.1 -device usb-kbd,bus=x0.0,port=2.2)
}

run_case() { # name kernel
    timeout 170 qemu-system-x86_64 -accel $ACC -kernel "$2" -m 256 \
        -append "osum vfs nokbd nosched noproc noring3 usb usbpoll script=sh /t/s.sh;exit" \
        -serial "file:$T/$1.ser" -display none -no-reboot -pidfile "$T/$1.pid" \
        -drive "file=$T/d.img,format=raw,if=ide,index=0" "${DEVS[@]}" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$T/$1.qerr" 2>&1 &
    for i in $(seq 1 60); do grep -aq '==ALIVE==' "$T/$1.ser" 2>/dev/null && break; sleep 2; done
    [ -f "$T/$1.pid" ] && kill "$(cat "$T/$1.pid")" 2>/dev/null; wait 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$T/$1.ser" > "$T/$1.txt" 2>/dev/null
}
hid_bound() { grep -acE "usb: port=.* class=03:.*driver=(mouse|kbd|hidgen)" "$T/$1.txt"; }
attach_fail_13() { grep -acE 'ATTACH-FAIL .* a=0x[0-9a-f]*d$' "$T/$1.txt"; }
high_slots() { grep -acE '^hiddesc [0-9]+ slot=1[2-7] ' "$T/$1.txt"; }
bound() { grep -ac 'usb: port=.*driver=' "$T/$1.txt"; }
first_event() { awk '/^e t=/ { print; exit }' "$T/$1.txt"; }

devices_seven
run_case seven "$KIMG"
grep -aq '==ALIVE==' "$T/seven.txt" && ok "seven: script reached the end" || bad "seven: script did not finish"
n=$(bound seven)
[ "$n" -ge 7 ] && ok "seven: all seven devices bound ($n)" || bad "seven: only $n devices bound"
grep -aq 'panic\|exception' "$T/seven.txt" && bad "seven: kernel panic or exception" || ok "seven: no panic or exception"

devices_overflow
run_case overflow "$KIMG"
grep -aq '==ALIVE==' "$T/overflow.txt" && ok "overflow: script reached the end" || bad "overflow: script did not finish"
grep -aqE '^h0p[0-9]+ .* f=15/[1-9]' "$T/overflow.txt" && ok "overflow: usbsum names the failed step (f=15/n)" || bad "overflow: no f=15 in usbsum"
grep -aqE 'ATTACH-FAIL .* a=0x[0-9a-f]*0f$' "$T/overflow.txt" && ok "overflow: ATTACH-FAIL event with step 15" || bad "overflow: no ATTACH-FAIL step 15 event"
first_event overflow | grep -aq 'ATTACH' && ok "overflow: attach events listed before polls" || bad "overflow: first event is not an attach event: $(first_event overflow)"
grep -aq 'panic\|exception' "$T/overflow.txt" && bad "overflow: kernel panic or exception" || ok "overflow: no panic or exception"

devices_dongle
run_case dongle "$KIMG"
grep -aq '==ALIVE==' "$T/dongle.txt" && ok "dongle: script reached the end" || bad "dongle: script did not finish"
h=$(hid_bound dongle)
[ "$h" -ge 2 ] && ok "dongle: mouse and keyboard behind the second hub got a HID driver ($h)" || bad "dongle: only $h HID drivers behind the second hub: $(grep -a 'usb: port=' "$T/dongle.txt" | tail -4)"
hs=$(high_slots dongle)
[ "$hs" -ge 1 ] && ok "dongle: HID report description lives in a high USB slot ($hs)" || bad "dongle: no hiddesc in slots 12..17"
grep -aq 'panic\|exception' "$T/dongle.txt" && bad "dongle: kernel panic or exception" || ok "dongle: no panic or exception"

if [ -n "${OLD_KERNEL:-}" ]; then
    devices_seven
    run_case oldseven "$OLD_KERNEL"
    o=$(bound oldseven)
    [ "$o" -le 6 ] && ok "counter-proof: old kernel binds at most six ($o)" || bad "counter-proof: old kernel bound $o"
    devices_overflow
    run_case oldover "$OLD_KERNEL"
    grep -aqE '^h0p[0-9]+ .* f=15/' "$T/oldover.txt" && bad "counter-proof: old kernel names step 15" || ok "counter-proof: old kernel has no f=15"
fi
if [ -n "${OLD_HID_KERNEL:-}" ]; then
    devices_dongle
    run_case olddongle "$OLD_HID_KERNEL"
    [ "$(attach_fail_13 olddongle)" -ge 2 ] && ok "counter-proof: old HID kernel cannot attach the dongle mouse and keyboard (step 13)" || bad "counter-proof: old HID kernel bound the dongle HID devices"
fi
echo "USBFULL: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
