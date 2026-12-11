#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/usbmulti/tether.sh -- USB tethering on a SECONDARY xHCI (Lenovo ThinkBook 21DL: two AMD 1022:1639).
#
# The phone model is the usbredir gadget `xiaomi-rndis` (2717:FF88, iface 0 RNDIS E0/01/03, iface 2 ADB FF/42/01),
# plugged into the second controller; a boot keyboard on the first makes that one the primary.
# MEASURES: driver rndis bound, link up, DHCP lease and ping over the second controller.
# COUNTER-PROOF: word `onehc` (only the primary controller) gets no rndis and no lease.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="$PWD/lib"
T=$(mktemp -d); PIDS=()
trap 'kill "${PIDS[@]}" 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/firnenv.sh
K=${HW_KERNEL:-$T/k.img}
if [ -z "${HW_KERNEL:-}" ]; then
    ./tools/build-kernel.sh "$K" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; exit 1; }
fi
bash tools/sync/build.sh "$T/bin" 0 sh sleep echo dhcp ping > "$T/b.txt" 2>&1 || { tail "$T/b.txt"; exit 1; }
GW=192.168.42.129
printf 'echo ==START==\nsleep 4\ndhcp\nping %s\nsleep 2\necho ==END==\n' "$GW" > "$T/s.sh"
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 8000 /bin/ /t/ \
    /bin/sh="$T/bin/sh.elf" /bin/sleep="$T/bin/sleep.elf" /bin/echo="$T/bin/echo.elf" \
    /bin/dhcp="$T/bin/dhcp.elf" /bin/ping="$T/bin/ping.elf" /t/s.sh="$T/s.sh" > "$T/mkfs.txt" 2>&1 \
    || { tail "$T/mkfs.txt"; exit 1; }
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm

# name base-port extra-kernel-words
run() {
    local n=$1 p=$2 words=$3
    qemu-system-x86_64 -M none -nodefaults -display none \
        -netdev user,id=u0,net=192.168.42.0/24,host=$GW,dhcpstart=192.168.42.100 \
        -netdev hubport,id=hp0,hubid=7,netdev=u0 \
        -netdev "dgram,id=s0,local.type=inet,local.host=127.0.0.1,local.port=$p,remote.type=inet,remote.host=127.0.0.1,remote.port=$((p+1))" \
        -netdev hubport,id=hp1,hubid=7,netdev=s0 > /dev/null 2>&1 &
    PIDS+=($!)
    sleep 1
    python3 -I tools/usbredir/usbdev.py --sock "$T/$n.sock" --profile xiaomi-rndis --net-local $((p+1)) --net-remote "$p" \
        --log "$T/$n.gadget" --max-secs 170 &
    PIDS+=($!)
    sleep 1
    cp -f "$T/d.img" "$T/$n.img"
    timeout 160 qemu-system-x86_64 -accel $ACC -kernel "$K" -m 256 \
        -append "osum nosched noproc nofs noring3 usb usbpoll nic $words nsvc=0 nwait=0 script=sh /t/s.sh;exit" \
        -serial "file:$T/$n.txt" -display none -no-reboot -nic none \
        -drive "file=$T/$n.img,format=raw,if=ide,index=0" \
        -device qemu-xhci,id=c1 -device qemu-xhci,id=c2 -device usb-kbd,bus=c1.0 \
        -chardev "socket,id=r0,path=$T/$n.sock,server=on,wait=off" -device usb-redir,chardev=r0,bus=c2.0 \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$T/$n.txt" > "$T/$n.klar"
}

BASE=$((48000 + ($$ % 400) * 4))
run multi "$BASE" ""
kill "${PIDS[@]}" 2>/dev/null; PIDS=()
run onehc "$((BASE + 2))" "onehc"

M="$T/multi.klar"; O="$T/onehc.klar"
chk() { grep -aq -- "$2" "$M" && ok "$1" || bad "$1 (missing: $2)"; }
echo "== phone (RNDIS E0/01/03 + ADB FF/42/01) on the second xHCI"
chk "second controller brought up" 'usb: xhci .* hc=1'
chk "driver rndis bound" 'driver=rndis'
chk "DHCP lease over RNDIS" 'dhcp: ack ip=192.168.42.'
chk "ping reply from the phone side" "octets from $GW"
grep -aq 'usb: rndis failed' "$M" && bad "rndis bring-up reported failure" || ok "rndis bring-up without failure"
echo "== counter-proof (word onehc = old behaviour: secondary controller not served)"
# The primary election probes every controller once, so a transient driver=rndis line is expected here.
grep -aq 'dhcp: ack ip=' "$O" && bad "onehc: lease without the secondary controller" || ok "onehc: no lease"
grep -aq "octets from $GW" "$O" && bad "onehc: ping answered" || ok "onehc: no ping reply"
echo "USBMULTI-TETHER: $pass passed, $fail failed"
if [ "$fail" -gt 0 ]; then
    grep -a "usb\|netdev\|dhcp\|rndis" "$M" | head -40
    exit 1
fi
exit 0
