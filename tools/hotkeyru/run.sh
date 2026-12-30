#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/hotkeyru/run.sh -- Win+letter in a layout beyond Latin-1 must not panic the kernel.
#
#   STICK_IMG=<new stick> OLD_STICK_IMG=<stick before the fix> bash /root/jarvis/bin/heavy bash tools/hotkeyru/run.sh
#
# Boots the stick in OVMF, cycles to the ru layout with Win+Space, presses Win+Q (latched code point 0x439) and
# expects an alive machine plus a "hk: super+" line. COUNTER-PROOF: OLD_STICK_IMG must die with the u64 as u8 panic.
set -uo pipefail
cd "$(dirname "$0")/../.."
RU_STEPS=5
T=$(mktemp -d); QP=
trap 'kill $QP 2>/dev/null; rm -rf "$T"' EXIT
. tools/lib/stick-img.sh
need_stick_img "$T" || exit 1

boot_and_press() {
    local img=$1
    cp --reflink=auto "$img" "$T/stick.img"; cp /usr/share/OVMF/OVMF_VARS_4M.fd "$T/vars.fd"; : > "$T/ser.txt"
    qemu-system-x86_64 -machine q35 -accel kvm -cpu host -smp 4 -m 2048 \
        -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file="$T/vars.fd" \
        -blockdev driver=file,node-name=sf,filename="$T/stick.img" -blockdev driver=raw,node-name=st,file=sf \
        -device qemu-xhci,id=xh1 -device usb-storage,bus=xh1.0,drive=st,bootindex=0 -device usb-kbd,bus=xh1.0 -device virtio-vga \
        -serial file:"$T/ser.txt" -monitor unix:"$T/mon",server,nowait -display none -no-reboot > "$T/q.log" 2>&1 &
    QP=$!
    local n=0
    while [ $n -lt 400 ] && ! grep -aq "desk: shell launcher start" "$T/ser.txt" && kill -0 $QP 2>/dev/null; do sleep 0.5; n=$((n+1)); done
    sleep 6
    local i
    for i in $(seq 1 $RU_STEPS); do mon "sendkey meta_l-spc"; sleep 1; done
    mon "sendkey meta_l-q"; sleep 3
    ALIVE=$(kill -0 $QP 2>/dev/null && echo 1 || echo 0)
    cp "$T/ser.txt" "$T/last.txt"; grep -a "^hk:\|kbd: layout" "$T/last.txt" | tail -4
    mon quit; wait $QP 2>/dev/null; QP=
}
mon() { printf '%s\n' "$1" | timeout 3 socat -t10 - UNIX-CONNECT:"$T/mon" > /dev/null 2>&1; }

fails=0
check() { if [ "$2" = ok ]; then echo "  OK    $1"; else echo "  FAIL  $1"; fails=$((fails+1)); fi; }

boot_and_press "$STICK_IMG"
check "layout is ru at the keypress" "$(grep -a "kbd: layout=" "$T/last.txt" | tail -1 | grep -aq "layout=ru" && echo ok)"
check "Win+Q latched in ru" "$(grep -aq '^hk: super+' "$T/last.txt" && echo ok)"
check "no u64 as u8 panic" "$(grep -aq 'integer overflow casting' "$T/last.txt" || echo ok)"
check "machine still alive" "$([ "$ALIVE" = 1 ] && echo ok)"

if [ -n "${OLD_STICK_IMG:-}" ]; then
    boot_and_press "$OLD_STICK_IMG"
    check "counter-proof: the old stick panics" "$(grep -aq 'integer overflow casting' "$T/last.txt" && echo ok)"
fi
[ $fails -eq 0 ] && echo "== result: OK" || echo "== result: FAIL ($fails)"
[ $fails -eq 0 ]
