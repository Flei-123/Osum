#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/ptrhot/run.sh -- gate "ptrhot": board without an i8042 (Surface Laptop 4) and a USB mouse plugged in AFTER boot.
# The pointer bounds used to be set only when a mouse existed at boot, so the pointer stayed clamped at 0,0 while the
# buttons still worked. Now the first pointer event adopts the screen size (serial `ps2m: adopted bounds WxH`).
# Usage: STICK_IMG=<osum-usb.img> [OLD_STICK_IMG=<image without the fix>] [READY_MARKER=<serial line>] bash tools/ptrhot/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=$(pwd)/tools/ptrhot
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
[ -f "${STICK_IMG:-}" ] || { echo "ptrhot: STICK_IMG=<osum-usb.img> required"; exit 1; }
KVM=(-accel tcg)
[ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

run_case() { # run_case <tag> <image> <plug yes|no>
    local tag=$1 img=$2 plug=$3 D=$T/$1
    mkdir -p "$D"
    cp -f "$img" "$D/stick.img"
    local off=$((2048 * 512))
    mcopy -o -i "$D/stick.img@@$off" ::/osboot.cfg "$D/l.conf" || return 1
    sed -i 's/^timeout .*/timeout 1/' "$D/l.conf"
    awk 'BEGIN{d=0} /^cmdline / && d==0 { d=1; print $0 " ps2gone"; next } { print }' "$D/l.conf" >"$D/l2.conf"
    mcopy -o -i "$D/stick.img@@$off" "$D/l2.conf" ::/osboot.cfg
    timeout 400 qemu-system-x86_64 "${KVM[@]}" -m 2048 -smp 4 \
        -device qemu-xhci,id=xhci \
        -drive if=none,id=stick,format=raw,file="$D/stick.img" \
        -device usb-storage,bus=xhci.0,drive=stick,bootindex=1 \
        -netdev user,id=n0 -device e1000e,netdev=n0 \
        -vga vmware -display none -no-reboot \
        -serial file:"$D/serial.txt" \
        -monitor unix:"$D/mon.sock",server,nowait \
        -qmp unix:"$D/qmp.sock",server,nowait >"$D/qemu.txt" 2>&1 &
    local pid=$!
    python3 -I "$HERE/drive.py" "$D/mon.sock" "$D/qmp.sock" "$D/serial.txt" "$plug" >"$D/py.txt" 2>&1 || true
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
    if [ -n "${KEEP:-}" ]; then
        mkdir -p "$KEEP"
        cp -f "$D/serial.txt" "$KEEP/$tag.serial.txt" 2>/dev/null
        cp -f "$D/py.txt" "$KEEP/$tag.py.txt" 2>/dev/null
    fi
    return 0
}

adopted() { grep -ac '^ps2m: adopted bounds [0-9]*x[0-9]*' "$T/$1/serial.txt"; }

run_case plugged "$STICK_IMG" yes
grep -aqF "${READY_MARKER:-glogin: ready}" "$T/plugged/serial.txt" && ok "login screen reached without PS/2" || bad "login screen not reached"
grep -aq 'ps2m: no i8042' "$T/plugged/serial.txt" && ok "board has no i8042 (ps2gone)" || bad "ps2gone not active"
[ "$(adopted plugged)" -ge 1 ] && ok "pointer bounds adopted after the late plug" || bad "pointer bounds never adopted (pointer stays at 0,0)"
run_case unplugged "$STICK_IMG" no
[ "$(adopted unplugged)" -eq 0 ] && ok "counter-proof: no mouse, no adoption" || bad "counter-proof: adoption without any pointer device"
if [ -n "${OLD_STICK_IMG:-}" ]; then
    run_case old "$OLD_STICK_IMG" yes
    [ "$(adopted old)" -eq 0 ] && ok "counter-proof: image without the fix never adopts" || bad "counter-proof: old image adopts"
fi
echo "ptrhot: $pass ok, $fail fail"
[ "$fail" = 0 ]
