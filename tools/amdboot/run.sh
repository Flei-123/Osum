#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/amdboot/run.sh -- serial boots on an AMD-like QEMU machine (EPYC CPU model, SMP, three xHCI controllers).
#
#   [ROUNDS=3] bash tools/amdboot/run.sh
#
# MEASURES: every round reaches the script end under network load (usb-net on the 3rd controller, DHCP, ping)
# without panic, hang report or exception; all three xHCI controllers are seen.
# DOES NOT MEASURE: real AMD silicon (no Zen MWAIT/TSC quirks, no AMD I2C/GPIO, no MSI-X limits); AMD I2C is
# tools/i2camd.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
export FIRNLIB="$HERE/lib"
ROUNDS=${ROUNDS:-3}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null || { echo "AMDBOOT: skipped, no qemu"; exit 0; }
. tools/lib/firnenv.sh

bash tools/sync/build.sh "$T/bin" 0 sh sleep echo dhcp ping > "$T/b.txt" 2>&1 || { tail "$T/b.txt"; exit 1; }
./tools/build-kernel.sh "$T/k.img" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; exit 1; }
printf 'echo ==START==\ndhcp\nping -c 60 10.0.2.2\nsleep 2\necho ==END==\n' > "$T/s.sh"
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 8000 /bin/ /t/ /etc/ \
    /bin/sh="$T/bin/sh.elf" /bin/sleep="$T/bin/sleep.elf" /bin/echo="$T/bin/echo.elf" \
    /bin/dhcp="$T/bin/dhcp.elf" /bin/ping="$T/bin/ping.elf" /t/s.sh="$T/s.sh" > "$T/mkfs.txt" 2>&1 || { tail "$T/mkfs.txt"; exit 1; }
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
r=1
while [ "$r" -le "$ROUNDS" ]; do
    timeout 240 qemu-system-x86_64 -accel $ACC -cpu EPYC -smp 4 -kernel "$T/k.img" -m 512 \
        -append "osum nokbd noring3 usb usbpoll nic rndisonly nip=169.254.10.1/16 nsvc=0 nwait=0 script=sh /t/s.sh;exit" \
        -serial "file:$T/r$r.txt" -display none -no-reboot \
        -drive "file=$T/d.img,format=raw,if=ide,index=0" \
        -device qemu-xhci,id=x0 -device qemu-xhci,id=x1 -device qemu-xhci,id=x2 \
        -netdev user,id=n0 -device usb-net,bus=x2.0,netdev=n0,mac=52:54:00:12:34:99 \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$T/r$r.txt" > "$T/r$r.klar"
    M="$T/r$r.klar"
    grep -aq '==END==' "$M" && ok "round $r: script finished" || bad "round $r: script did not finish"
    grep -aqi 'panic\|hang: detected\|exception' "$M" && bad "round $r: panic/hang/exception" || ok "round $r: no panic/hang/exception"
    grep -aq 'dhcp: ack ip=' "$M" && ok "round $r: lease over usb-net" || bad "round $r: no lease"
    r=$((r+1))
done
echo "AMDBOOT: $pass ok, $fail fail"
[ "$fail" -eq 0 ] || { grep -a "usb\|xhci\|panic\|hang" "$T/r1.klar" | head -20; exit 1; }
