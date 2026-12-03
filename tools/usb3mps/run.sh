#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# USB 3 EP0 max packet: a SuperSpeed stick (qemu-xhci + usb-storage) reports
# bMaxPacketSize0=9, which means 512 bytes. QEMU tolerates a wrong EP0 size,
# real Intel xHCs (Dell Lynx Point) time out, so the gate checks the value.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
export FIRNLIB="$HERE/lib"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null || { echo "USB3MPS: skipped, no qemu"; exit 0; }
. tools/lib/firnenv.sh
bash tools/sync/build.sh "$T/bin" 0 sh sleep echo > "$T/b.txt" 2>&1 || { tail "$T/b.txt"; exit 1; }
KIMG="${1:-}"
if [ -z "$KIMG" ]; then
    ./tools/build-kernel.sh "$T/k.img" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; exit 1; }
    KIMG="$T/k.img"
fi
printf 'echo ==START==\nsleep 1\necho ==ALIVE==\n' > "$T/s.sh"
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 8000 /bin/ /t/ /etc/ \
    /bin/sh="$T/bin/sh.elf" /bin/sleep="$T/bin/sleep.elf" /bin/echo="$T/bin/echo.elf" /t/s.sh="$T/s.sh" > "$T/mkfs.txt" 2>&1 || { tail "$T/mkfs.txt"; exit 1; }
dd if=/dev/zero of="$T/stick.img" bs=1M count=16 status=none
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm

timeout 170 qemu-system-x86_64 -accel $ACC -kernel "$KIMG" -m 256 \
    -append "osum nokbd nosched noproc nofs noring3 usb usbpoll script=sh /t/s.sh;exit" \
    -serial "file:$T/ser.txt" -display none -no-reboot -pidfile "$T/q.pid" \
    -drive "file=$T/d.img,format=raw,if=ide,index=0" \
    -drive "file=$T/stick.img,format=raw,if=none,id=stick" \
    -device qemu-xhci,id=x0 -device usb-storage,bus=x0.0,drive=stick -device usb-kbd,bus=x0.0 \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$T/qerr.txt" 2>&1 &
for i in $(seq 1 75); do grep -aq '==ALIVE==' "$T/ser.txt" 2>/dev/null && break; sleep 2; done
[ -f "$T/q.pid" ] && kill "$(cat "$T/q.pid")" 2>/dev/null; wait 2>/dev/null
tr -cd '\11\12\15\40-\176' < "$T/ser.txt" > "$T/klar.txt" 2>/dev/null
grep -a 'usb: port=' "$T/klar.txt" | head -4

grep -aq 'panic' "$T/klar.txt" && bad "no kernel panic" || ok "no kernel panic"
stick=$(grep -a 'usb: port=.*driver=msc' "$T/klar.txt" | head -1)
[ -n "$stick" ] && ok "stick enumerated and bound to msc" || bad "stick enumerated and bound to msc"
case "$stick" in *" speed=4 "*) ok "stick runs at SuperSpeed";; *) bad "stick runs at SuperSpeed";; esac
case "$stick" in *" mps0=512 "*) ok "SuperSpeed EP0 max packet is 512";; *) bad "SuperSpeed EP0 max packet is 512 (got mps0=${stick##*mps0=})";; esac
grep -aq 'usb: port=.*speed=[12] .*mps0=8 .*driver=kbd' "$T/klar.txt" && ok "full-speed keyboard keeps EP0 size 8" || bad "full-speed keyboard keeps EP0 size 8"
grep -aq '==ALIVE==' "$T/klar.txt" && ok "script reached the end" || bad "script did not finish"
echo "USB3MPS: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
