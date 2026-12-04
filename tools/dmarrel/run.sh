#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Firmware with pre-boot DMA protection (Surface Laptop 4) can hand over with VT-d translation on
# and no mappings, which blocks all xHCI ring DMA. `dmarsim` reproduces that hand-over on q35 with
# intel-iommu; the kernel must turn translation off and enumerate the stick. `dmarkeep` is the
# counter-proof (the old behaviour): the stick must stay invisible.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
export FIRNLIB="$HERE/lib"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null || { echo "DMARREL: skipped, no qemu"; exit 0; }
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

run_case() { # name extra-boot-words
    timeout 170 qemu-system-x86_64 -machine q35 -accel $ACC -kernel "$KIMG" -m 256 \
        -append "osum nokbd nosched noproc nofs noring3 usb usbpoll $2 script=sh /t/s.sh;exit" \
        -serial "file:$T/$1.ser" -display none -no-reboot -pidfile "$T/$1.pid" \
        -device intel-iommu \
        -drive "file=$T/d.img,format=raw,if=ide,index=0" \
        -drive "file=$T/stick.img,format=raw,if=none,id=stick" \
        -device qemu-xhci,id=x0 -device usb-storage,bus=x0.0,drive=stick \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$T/$1.qerr" 2>&1 &
    for i in $(seq 1 60); do grep -aq '==ALIVE==' "$T/$1.ser" 2>/dev/null && break; sleep 2; done
    [ -f "$T/$1.pid" ] && kill "$(cat "$T/$1.pid")" 2>/dev/null; wait 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$T/$1.ser" > "$T/$1.txt" 2>/dev/null
}

run_case fixed "dmarsim"
grep -a 'dmar: unit' "$T/fixed.txt" | head -3
grep -aq 'dmar: unit 0 translation forced on' "$T/fixed.txt" && ok "test hand-over: translation was on" || bad "test hand-over did not enable translation"
grep -aq 'dmar: unit .* turned off by us' "$T/fixed.txt" && ok "kernel turned translation off" || bad "kernel left translation on"
grep -aq 'usb: port=.*driver=msc' "$T/fixed.txt" && ok "stick enumerated and bound to msc" || bad "stick not enumerated"
grep -aq 'panic' "$T/fixed.txt" && bad "no kernel panic" || ok "no kernel panic"

run_case kept "dmarsim dmarkeep"
grep -aq 'dmar: unit 0 translation forced on' "$T/kept.txt" && ok "counter-proof: translation was on" || bad "counter-proof: translation not enabled"
grep -aq 'usb: port=.*driver=msc' "$T/kept.txt" && bad "counter-proof: stick enumerated although DMA is blocked" || ok "counter-proof: stick invisible without the release"

run_case plain ""
grep -aq 'dmar: unit' "$T/plain.txt" && bad "no translation messages without firmware hand-over" || ok "plain boot: no translation messages"
grep -aq 'usb: port=.*driver=msc' "$T/plain.txt" && ok "plain boot: stick enumerated" || bad "plain boot: stick not enumerated"
echo "DMARREL: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
