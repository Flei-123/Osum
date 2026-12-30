#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/stickpull/run.sh -- pulling the boot stick while the root lives on it must not hang the machine.
#
#   STICK_IMG=<new stick> OLD_STICK_IMG=<stick before the fix> bash /root/jarvis/bin/heavy bash tools/stickpull/run.sh
#
# Boots the stick in OVMF, waits for the desktop, removes the usb-storage device (monitor device_del) and then
# keeps the machine busy with key presses. Expects no "hang: detected" watchdog reset, a live QEMU and serial
# output after the pull. COUNTER-PROOF: OLD_STICK_IMG must hit the watchdog.
set -uo pipefail
cd "$(dirname "$0")/../.."
SETTLE_S=6
OBSERVE_S=${OBSERVE_S:-40}
KEYS_AFTER_MIN=10
T=$(mktemp -d); QP=
trap 'kill $QP 2>/dev/null; rm -rf "$T"' EXIT
. tools/lib/stick-img.sh
need_stick_img "$T" || exit 1

mon() { printf '%s\n' "$1" | timeout 3 socat -t10 - UNIX-CONNECT:"$T/mon" > /dev/null 2>&1; }

pull_stick() {
    local img=$1
    cp --reflink=auto "$img" "$T/stick.img"; cp /usr/share/OVMF/OVMF_VARS_4M.fd "$T/vars.fd"; : > "$T/ser.txt"
    qemu-system-x86_64 -machine q35 -accel kvm -cpu host -smp 4 -m 2048 \
        -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file="$T/vars.fd" \
        -blockdev driver=file,node-name=sf,filename="$T/stick.img" -blockdev driver=raw,node-name=st,file=sf \
        -device qemu-xhci,id=xh1 -device usb-storage,id=stick,bus=xh1.0,drive=st,bootindex=0 -device usb-kbd,bus=xh1.0 -device virtio-vga \
        -serial file:"$T/ser.txt" -monitor unix:"$T/mon",server,nowait -display none -no-reboot > "$T/q.log" 2>&1 &
    QP=$!
    local n=0
    while [ $n -lt 400 ] && ! grep -aq "desk: shell launcher start" "$T/ser.txt" && kill -0 $QP 2>/dev/null; do sleep 0.5; n=$((n+1)); done
    sleep $SETTLE_S
    BOOTED=$(grep -aq "desk: shell launcher start" "$T/ser.txt" && echo 1 || echo 0)
    local k
    for k in $(seq 1 ${PRE_LAUNCH:-3}); do mon "sendkey meta_l-e"; sleep ${LAUNCH_GAP_S:-0.2}; done
    mon "device_del stick"
    local t=0
    while [ $t -lt $OBSERVE_S ]; do
        mon "sendkey meta_l-e"; sleep 1; t=$((t+1))
        grep -aq "^hang: detected" "$T/ser.txt" && break
    done
    ALIVE=$(kill -0 $QP 2>/dev/null && echo 1 || echo 0)
    cp "$T/ser.txt" "$T/last.txt"
    mon quit; wait $QP 2>/dev/null; QP=
}

fails=0
check() { if [ "$2" = ok ]; then echo "  OK    $1"; else echo "  FAIL  $1"; fails=$((fails+1)); fi; }

pull_stick "$STICK_IMG"
check "desktop reached before the pull" "$([ "$BOOTED" = 1 ] && echo ok)"
check "no watchdog reset after the pull" "$(grep -aq '^hang: detected' "$T/last.txt" || echo ok)"
check "machine still alive" "$([ "$ALIVE" = 1 ] && echo ok)"
check "unplug seen" "$(grep -aq 'usb: unplug' "$T/last.txt" && echo ok)"
check "boot stick removal reported" "$(grep -aq 'wechsel: boot stick gone' "$T/last.txt" && echo ok)"
check "keys still handled after the pull" "$([ "$(sed -n '/usb: unplug/,$p' "$T/last.txt" | grep -ac '^hk: super+e')" -ge $KEYS_AFTER_MIN ] && echo ok)"
cp "$T/last.txt" "${KEEP_SERIAL:-/dev/null}" 2>/dev/null

if [ -n "${OLD_STICK_IMG:-}" ]; then
    pull_stick "$OLD_STICK_IMG"
    check "counter-proof: the old stick hits the watchdog" "$(grep -aq '^hang: detected' "$T/last.txt" && echo ok)"
fi
[ $fails -eq 0 ] && echo "== result: OK" || echo "== result: FAIL ($fails)"
[ $fails -eq 0 ]
