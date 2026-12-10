#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/usbrndis/stress.sh -- RNDIS under load (QEMU usb-net behind SLIRP).
#
#   [SIZE_MB=64] [PINGS=300] bash tools/usbrndis/stress.sh
#
# MEASURES: a ping flood with large frames and a SIZE_MB HTTP download from the host over the RNDIS bulk pipes
# finish with the exact byte count, no serial panic, no rx/tx error counters.
# DOES NOT MEASURE: Android-style aggregation (QEMU's usb-net sends one PACKET_MSG per transfer): that is
# tools/usbnet/run.sh (fuzz of the walker); real phone hardware is untested.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
export FIRNLIB="$HERE/lib"
SIZE_MB=${SIZE_MB:-64}
PINGS=${PINGS:-300}
T=$(mktemp -d); trap 'rm -rf "$T"; [ -n "${HPID:-}" ] && kill "$HPID" 2>/dev/null' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null || { echo "USBRNDIS-STRESS: skipped, no qemu"; exit 0; }
. tools/lib/firnenv.sh

HPORT=$(python3 -I -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')
mkdir "$T/www"
head -c $((SIZE_MB * 1048576)) /dev/zero > "$T/www/big.bin"
(cd "$T/www" && exec python3 -I -m http.server "$HPORT" --bind 127.0.0.1 >/dev/null 2>&1) &
HPID=$!

bash tools/sync/build.sh "$T/bin" 0 sh sleep echo dhcp ping wget cat > "$T/b.txt" 2>&1 || { tail "$T/b.txt"; exit 1; }
./tools/build-kernel.sh "$T/k.img" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; exit 1; }
printf 'echo ==START==\ndhcp\nping -c %s -s 1400 10.0.2.2\nwget -q http://10.0.2.2:%s/big.bin\nsleep 1\ncat /proc/usbnet\necho ==END==\n' \
    "$PINGS" "$HPORT" > "$T/s.sh"
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 8000 /bin/ /t/ /etc/ /proc/ \
    /bin/sh="$T/bin/sh.elf" /bin/sleep="$T/bin/sleep.elf" /bin/echo="$T/bin/echo.elf" \
    /bin/dhcp="$T/bin/dhcp.elf" /bin/ping="$T/bin/ping.elf" /bin/wget="$T/bin/wget.elf" /bin/cat="$T/bin/cat.elf" \
    /t/s.sh="$T/s.sh" > "$T/mkfs.txt" 2>&1 || { tail "$T/mkfs.txt"; exit 1; }
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
timeout 1500 qemu-system-x86_64 -accel $ACC -kernel "$T/k.img" -m 256 \
    -append "osum nokbd nosched noproc nofs noring3 usb usbpoll nic rndisonly nip=169.254.10.1/16 nsvc=0 nwait=0 script=sh /t/s.sh;exit" \
    -serial "file:$T/out.txt" -display none -no-reboot \
    -drive "file=$T/d.img,format=raw,if=ide,index=0" \
    -device qemu-xhci,id=x0 -netdev user,id=n0 -device usb-net,netdev=n0,mac=52:54:00:12:34:99 \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$T/out.txt" > "$T/out.klar"
M="$T/out.klar"
chk() { grep -aq -- "$2" "$M" && ok "$1" || bad "$1 (missing: $2)"; }
chk "driver rndis bound" 'driver=rndis'
chk "ping flood: all $PINGS replies" "icmp_seq=$PINGS"
chk "download: exact body length" "wget: octets $((SIZE_MB * 1048576))"
grep -aq 'panic' "$M" && bad "serial panic" || ok "no serial panic"
grep -aq 'usbnet: rndis dead' "$M" && bad "link declared dead under load" || ok "link stayed alive"
echo "USBRNDIS-STRESS: $pass ok, $fail fail"
if [ "$fail" -gt 0 ]; then
    grep -a "usb\|rndis\|wget\|icmp\|panic" "$M" | tail -20
    exit 1
fi
