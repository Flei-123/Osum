#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh >/dev/null 2>&1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
K=${HW_KERNEL:-$T/k.mb}
if [ -z "${HW_KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$K" >"$T/build.log" 2>&1 || { echo "build failed"; tail -20 "$T/build.log"; exit 1; }
fi
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 32768 --v3 /lib/ >/dev/null 2>&1
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
fld() { grep -a '^hidwin: keys' "$T/$1.txt" | tail -1 | sed -n "s/.* $2=\([0-9]*\).*/\1/p"; }

launch() {
    local tag=$1 words=$2; shift 2
    cp -f "$T/d.img" "$T/$tag.img"
    timeout 120 $QEMU_X86 -kernel "$K" -m 512 -append "$words ehcitest" -serial "file:$T/$tag.txt" \
        -display none -no-reboot -vga std -drive "file=$T/$tag.img,format=raw,if=ide,index=0" \
        -qmp "unix:$T/$tag.sock,server=on,wait=off" "$@" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
}
head -c 4194304 /dev/zero > "$T/u.img"
ehkeys() { grep -a '^ehci: enum=' "$T/$1.txt" | sed -n 's/.* keys=\([0-9]*\).*/\1/p' | sort -n | tail -1; }
drive() { python3 tools/usbhid/drive.py "$T/$1.sock" "$T/$1.txt" "$2" >/dev/null 2>&1 & }

launch one  "usb hidgen" -device qemu-xhci,id=c1 -device usb-mouse,bus=c1.0 -device usb-kbd,bus=c1.0
launch ab   "usb hidgen" -device qemu-xhci,id=c1 -device qemu-xhci,id=c2 -device usb-kbd,bus=c1.0 -device usb-mouse,bus=c2.0
launch ba   "usb hidgen" -device qemu-xhci,id=c1 -device qemu-xhci,id=c2 -device usb-mouse,bus=c1.0 -device usb-kbd,bus=c2.0
sleep 2; drive one both; drive ab both; drive ba both; wait
launch tri  "usb hidgen" -device qemu-xhci,id=c1 -device qemu-xhci,id=c2 -device qemu-xhci,id=c3 -device usb-kbd,bus=c1.0 -device usb-mouse,bus=c3.0
launch onehc_ab "usb hidgen onehc" -device qemu-xhci,id=c1 -device qemu-xhci,id=c2 -device usb-kbd,bus=c1.0 -device usb-mouse,bus=c2.0
launch onehc_ba "usb hidgen onehc" -device qemu-xhci,id=c1 -device qemu-xhci,id=c2 -device usb-mouse,bus=c1.0 -device usb-kbd,bus=c2.0
sleep 2; drive tri both; drive onehc_ab both; drive onehc_ba both; wait
launch oh_ab "usb hidgen" -device pci-ohci,id=o1 -device pci-ohci,id=o2 -device usb-kbd,bus=o1.0 -device usb-mouse,bus=o2.0
launch oh_ba "usb hidgen" -device pci-ohci,id=o1 -device pci-ohci,id=o2 -device usb-mouse,bus=o1.0 -device usb-kbd,bus=o2.0
launch oh_one_ab "usb hidgen onehc" -device pci-ohci,id=o1 -device pci-ohci,id=o2 -device usb-kbd,bus=o1.0 -device usb-mouse,bus=o2.0
launch oh_one_ba "usb hidgen onehc" -device pci-ohci,id=o1 -device pci-ohci,id=o2 -device usb-mouse,bus=o1.0 -device usb-kbd,bus=o2.0
sleep 2; drive oh_ab both; drive oh_ba both; drive oh_one_ab both; drive oh_one_ba both; wait
# Four machines share this image at the same time: no write lock, or the later ones fail to start.
EHU="-drive file=$T/u.img,if=none,id=u,format=raw,file.locking=off"
XHU=$EHU
launch eh_two "usb hidgen ehci" -device usb-ehci,id=e1 -device usb-ehci,id=e2 -device usb-mouse,bus=e1.0 -device usb-kbd,bus=e2.0
launch eh_onehc "usb hidgen ehci onehc" -device usb-ehci,id=e1 -device usb-ehci,id=e2 -device usb-mouse,bus=e1.0 -device usb-kbd,bus=e2.0
launch eh_msc "usb hidgen ehci" $EHU -device usb-ehci,id=e1 -device usb-ehci,id=e2 -device usb-storage,bus=e2.0,drive=u
launch eh_msc_onehc "usb hidgen ehci onehc" $EHU -device usb-ehci,id=e1 -device usb-ehci,id=e2 -device usb-storage,bus=e2.0,drive=u
launch xh_msc "usb hidgen" $XHU -device qemu-xhci,id=c1 -device qemu-xhci,id=c2 -device usb-kbd,bus=c1.0 -device usb-mouse,bus=c1.0 -device usb-storage,bus=c2.0,drive=u
launch xh_msc_onehc "usb hidgen onehc" $XHU -device qemu-xhci,id=c1 -device qemu-xhci,id=c2 -device usb-kbd,bus=c1.0 -device usb-mouse,bus=c1.0 -device usb-storage,bus=c2.0,drive=u
sleep 2; drive eh_two both; drive eh_onehc both; wait

chk() {
    local v; v=$(fld "$2" "$3"); v=${v:-0}
    if [ "$v" -ge "$4" ]; then ok "$1 ($3=$v)"; else bad "$1 ($3=$v, expected >=$4)"; fi
}
echo "== one controller (regression)"
chk "one: keys" one keys 3
chk "one: moves" one moves 3
echo "== two controllers, keyboard and mouse on different ones"
chk "kbd@c1 mouse@c2: keys" ab keys 3
chk "kbd@c1 mouse@c2: moves" ab moves 3
chk "mouse@c1 kbd@c2: keys" ba keys 3
chk "mouse@c1 kbd@c2: moves" ba moves 3
echo "== three controllers"
chk "kbd@c1 mouse@c3: keys" tri keys 3
chk "kbd@c1 mouse@c3: moves" tri moves 3
grep -aq '^usb: xhci .* hc=2' "$T/tri.txt" && ok "third controller initialised" || bad "third controller initialised"
echo "== two EHCI controllers, keyboard and stick on the second one"
ek=$(ehkeys eh_two); ek=${ek:-0}
[ "$ek" -ge 3 ] && ok "ehci kbd@e2: keys (keys=$ek)" || bad "ehci kbd@e2: keys (keys=$ek, expected >=3)"
grep -aq 'selftest lba=0  ok=1' "$T/eh_msc.txt" && ok "ehci stick@e2: sector 0 read" || bad "ehci stick@e2: sector 0 read"
ek=$(ehkeys eh_onehc); ek=${ek:-0}
[ "$ek" -ge 3 ] && bad "onehc ehci kbd@e2 still works (keys=$ek)" || ok "onehc ehci kbd@e2 is not served (keys=$ek)"
grep -aq 'selftest lba=0  ok=1' "$T/eh_msc_onehc.txt" && bad "onehc ehci stick@e2 still works" || ok "onehc ehci stick@e2 is not served"
echo "== two xHCI controllers, keyboard and mouse on the first, stick on the second (r1440)"
# The election pass binds the stick once; the second bind comes from the secondary window that serves it for good.
n=$(grep -ac 'driver=msc' "$T/xh_msc.txt")
[ "$n" -ge 2 ] && ok "xhci stick@c2 bound by the secondary window ($n msc binds)" || bad "xhci stick@c2 not bound by the secondary window ($n msc binds)"
n=$(grep -ac 'driver=msc' "$T/xh_msc_onehc.txt")
[ "$n" -ge 2 ] && bad "onehc xhci stick@c2 still served ($n msc binds)" || ok "onehc xhci stick@c2 is not served ($n msc binds)"
echo "== two OHCI controllers, keyboard and mouse on different ones"
chk "ohci kbd@o1 mouse@o2: keys" oh_ab keys 3
chk "ohci kbd@o1 mouse@o2: moves" oh_ab moves 3
chk "ohci mouse@o1 kbd@o2: keys" oh_ba keys 3
chk "ohci mouse@o1 kbd@o2: moves" oh_ba moves 3
echo "== counter-proof (word onehc = old single-controller behaviour)"
ka=$(fld onehc_ab keys); ma=$(fld onehc_ab moves); kb=$(fld onehc_ba keys); mb=$(fld onehc_ba moves)
ka=${ka:-0}; ma=${ma:-0}; kb=${kb:-0}; mb=${mb:-0}
if [ "$ka" -ge 3 ] && [ "$ma" -ge 3 ]; then bad "onehc kbd@c1 mouse@c2 still saw both (keys=$ka moves=$ma)"; else ok "onehc kbd@c1 mouse@c2 misses a device (keys=$ka moves=$ma)"; fi
if [ "$kb" -ge 3 ] && [ "$mb" -ge 3 ]; then bad "onehc mouse@c1 kbd@c2 still saw both (keys=$kb moves=$mb)"; else ok "onehc mouse@c1 kbd@c2 misses a device (keys=$kb moves=$mb)"; fi
for t in oh_one_ab oh_one_ba; do
    k=$(fld $t keys); m=$(fld $t moves); k=${k:-0}; m=${m:-0}
    if [ "$k" -ge 3 ] && [ "$m" -ge 3 ]; then bad "onehc $t still saw both OHCI devices (keys=$k moves=$m)"; else ok "onehc $t misses a device (keys=$k moves=$m)"; fi
done
echo "USBMULTI: $pass passed, $fail failed"
bash tools/usbmulti/tether.sh || fail=$((fail+1))
[ $fail -eq 0 ]
