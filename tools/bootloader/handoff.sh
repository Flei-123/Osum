#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
set -u
cd "$(dirname "$0")/../.."
. tools/bootloader/lib.sh
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
MAX_SHOTS=${HANDOFF_MAX_SHOTS:-120}
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
osb_prepare "$D" || { echo "HANDOFF: prepare failed"; exit 1; }

echo "== checker counter-proof: a black text block in the sky is rejected =="
python3 -I -c "
from PIL import Image, ImageDraw
img = Image.new('RGB', (640, 400), (2, 4, 13))
img.save('$D/clean.ppm')
ImageDraw.Draw(img).rectangle((40, 30, 300, 48), fill=(0, 0, 0))
img.save('$D/barred.ppm')"
python3 -I tools/bootloader/shotcheck.py nobars "$D/clean.ppm" && ok "clean sky accepted" || bad "clean sky rejected"
python3 -I tools/bootloader/shotcheck.py nobars "$D/barred.ppm" && bad "black block accepted" || ok "black block rejected"

echo "== default animation: the last splash frame carries no hidden console text blocks =="
python3 tools/bootloader/mkcfg.py "$D/stick.cfg" "$D/hand.cfg" --timeout 0 --logo /osboot.logo > /dev/null
osb_with_cfg "$D" hand "$D/hand.cfg"
OSB_QEMU_EXTRA="-vga none -device virtio-vga -device usb-kbd -device usb-tablet -smp 4" osb_start "$D" hand "$D/hand.base" q35 xhci
if osb_wait_text "$D" hand "osboot" 90; then
    shots=0; lit=0; last_rc=2
    while [ "$shots" -lt "$MAX_SHOTS" ] && ! grep -aq "^smp: cpus" "$D/hand.txt"; do
        shots=$((shots+1))
        printf "screendump %s\n" "$D/h$shots.ppm" | timeout 10 socat -t10 - "UNIX-CONNECT:$D/hand.mon" > /dev/null 2>&1; sleep 0.05
        python3 -I tools/bootloader/shotcheck.py nobars "$D/h$shots.ppm" > "$D/h$shots.txt" 2>&1
        rc=$?
        [ "$rc" -eq 2 ] && continue
        lit=$((lit+1)); last_rc=$rc; last_note=$(cat "$D/h$shots.txt")
    done
    [ "$lit" -ge 1 ] && ok "$lit splash frames captured before the kernel took over" || bad "no splash frame captured"
    [ "$last_rc" -eq 0 ] && ok "last splash frame before the kernel is clean: $last_note" || bad "last splash frame before the kernel carries black text blocks: ${last_note:-none}"
else
    bad "osboot did not start"
fi
osb_stop "$D" hand

echo "HANDOFF: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
