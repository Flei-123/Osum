#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   STICK_IMG=<new stick> [OLD_STICK_IMG=<stick before the fix>] [CASES="1 2 3"] bash tools/stickroot/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
STICK_IMG=${STICK_IMG:?STICK_IMG = stick image built from this tree}
OLD_STICK_IMG=${OLD_STICK_IMG:-}
CASES=${CASES:-1 2 3 4 5 6 7}
. tools/stickroot/lib.sh

new_disk() { # out kind(complete|pending)
    cp --reflink=auto "$STICK_IMG" "$1"
    sgdisk -G -u 1:R -u 2:R "$1" >/dev/null 2>&1
    [ "$2" = pending ] && python3 -I tools/stickroot/mkvariants.py pending "$1"
    return 0
}

sata_args() { SATA=(-device ich9-ahci,id=ahci -drive "file=$D/disk.img,format=raw,if=none,id=sdisk" -device ide-hd,drive=sdisk,bus=ahci.0); }

case1() {
    echo "== 1. stick reports ${RETURN_SECS} s late, no disk: the kernel waits and finds it by partition GUID =="
    boot late "$STICK_IMG" late
    mounted && ok "root mounted" || bad "no root"
    saw 'rootsel: boot partition found on' && saw 'ROOT, blocks=' && ok "found by boot partition GUID" || bad "boot partition not found"
    saw 'still waiting for the boot partition' && ok "kernel retried while the stick was absent" || bad "no retry line"
    stop case1
}

case2() {
    echo "== 2. late stick, complete system on SATA: the stick wins =="
    new_disk "$D/disk.img" complete; sata_args
    boot latedisk "$STICK_IMG" late "${SATA[@]}"
    mounted && saw 'boot partition found on' && ok "stick root mounted" || bad "stick not taken"
    saw 'sata -- ROOT' && bad "the SATA disk became root" || ok "SATA disk not taken"
    stop case2
}

case3() {
    echo "== 3. late stick, half installed SATA disk (pending root) =="
    new_disk "$D/disk.img" pending; sata_args
    boot halfdisk "$STICK_IMG" late "${SATA[@]}"
    mounted && saw 'boot partition found on' && ok "stick root mounted" || bad "stick not taken"
    saw 'sata -- ROOT' && bad "the half installed disk became root" || ok "half installed disk not taken"
    stop case3
}

case4() {
    echo "== 4. two USB controllers, a decoy stick with a broken root on the first =="
    cp "$STICK_IMG" "$D/decoy.img"
    sgdisk -G -u 1:R -u 2:R "$D/decoy.img" >/dev/null 2>&1
    python3 -I tools/stickroot/mkvariants.py zeroroot "$D/decoy.img" "$ROOT_START_SECTOR"
    boot multi "$STICK_IMG" none -device qemu-xhci,id=xh0 -drive "file=$D/decoy.img,format=raw,if=none,id=decoy" -device usb-storage,bus=xh0.0,drive=decoy
    mounted && saw 'boot partition found on' && ok "right stick chosen next to the decoy" || bad "root not mounted"
    stop case4
}

case5() {
    echo "== 5. stick never comes back: RAM copy with notice =="
    boot spare "$STICK_IMG" gone
    mounted && ok "desktop system came up" || bad "no root"
    saw 'using the RAM copy' && ok "RAM copy path logged" || bad "RAM copy path missing"
    # The notice (with the stick diagnosis) holds the screen ~15 s in a loop that never schedules; it must stay under the 20 s soft-lockup limit.
    saw 'soft lockup on cpu' && bad "notice hold trips the soft-lockup detector" || ok "notice hold stays below the soft-lockup limit"
    stop case5
}

case6() {
    echo "== 6. stick never comes back, no RAM copy: message on screen =="
    cp "$STICK_IMG" "$D/nomod.img"
    mcopy -i "$D/nomod.img@@$ESP_OFFSET" ::/osboot.cfg "$D/osboot.cfg"
    python3 -I tools/stickroot/dropmodule.py "$D/osboot.cfg"
    mcopy -o -i "$D/nomod.img@@$ESP_OFFSET" "$D/osboot.cfg" ::/osboot.cfg
    boot nomod "$D/nomod.img" gone
    saw 'boot partition not found after' && ok "search gave up after the wait" || bad "no give-up line"
    mon "screendump $D/fail.ppm"; sleep 2
    python3 -I -c "from PIL import Image; Image.open('$D/fail.ppm').resize((1600,1200)).save('$D/fail.png')" 2>/dev/null
    local ocr; ocr=$(tesseract "$D/fail.png" - 2>/dev/null)
    if grep -qi "No system found" <<<"$ocr"; then ok "screen says: No system found"; else bad "no message on the screen"; fi
    if grep -qi "turned off by kernel" <<<"$ocr"; then ok "screen shows the USB/VT-d diagnosis"; else bad "no USB diagnosis on the screen"; fi
    stop case6
}

case7() {
    echo "== 7. counter-proof: the stick before the fix, same late stick =="
    [ -n "$OLD_STICK_IMG" ] || { echo "  (OLD_STICK_IMG not set)"; return; }
    boot old "$OLD_STICK_IMG" late
    if mounted; then bad "old stick mounted a root anyway"; else ok "old code found no root (silent end)"; fi
    stop case7
}

for n in 1 2 3 4 5 6 7; do use_case $n && case$n; done
echo "STICKROOT: $pass ok, $fail fail"
[ "$fail" = 0 ]
