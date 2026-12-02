#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   STICK_IMG=<new stick> [OLD_STICK_IMG=<stick before the fix>] [CASES="1 2 3"] bash tools/stickroot/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
STICK_IMG=${STICK_IMG:?STICK_IMG = stick image built from this tree}
OLD_STICK_IMG=${OLD_STICK_IMG:-}
CASES=${CASES:-1 2 3 4 5 6 7}
RETURN_SECS=${RETURN_SECS:-12}
BOOT_SECS=${BOOT_SECS:-150}
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
ESP_OFFSET=1048576
ROOT_START_SECTOR=145408
for tool in qemu-system-x86_64 socat sgdisk mcopy tesseract python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "STICKROOT: skipped, $tool missing"; exit 0; }
done
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
D=$(mktemp -d)
QP=
trap 'kill $QP 2>/dev/null; rm -rf "$D"' EXIT
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

use_case() { case " $CASES " in *" $1 "*) return 0;; esac; return 1; }
mon() { printf '%s\n' "$1" | timeout 10 socat - "UNIX-CONNECT:$D/mon" >> "$D/mon.log" 2>&1; }

wait_line() { # pattern seconds
    local t=0
    while [ "$t" -lt $(( $2 * 10 )) ]; do
        grep -aq "$1" "$D/ser.txt" 2>/dev/null && return 0
        kill -0 "$QP" 2>/dev/null || return 1
        sleep 0.1; t=$((t+1))
    done
    return 1
}

boot() { # name image mode extra-qemu-args...
    local name=$1 img=$2 mode=$3; shift 3
    rm -f "$D/ser.txt" "$D/mon" "$D/mon.log"
    cp --reflink=auto "$img" "$D/stick.img"
    cp "$OVMF_VARS" "$D/vars.fd"
    qemu-system-x86_64 -machine q35 "${KVM[@]}" -smp 4 -m 2048 \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=$D/vars.fd" \
        -blockdev "driver=file,node-name=stickfile,filename=$D/stick.img" -blockdev "driver=raw,node-name=stick,file=stickfile" \
        -device qemu-xhci,id=xh1 -device usb-storage,id=stickdev,bus=xh1.0,drive=stick,bootindex=0 \
        -device usb-kbd,bus=xh1.0 -device virtio-vga "$@" \
        -serial "file:$D/ser.txt" -monitor "unix:$D/mon,server,nowait" -display none -no-reboot > "$D/q.log" 2>&1 &
    QP=$!
    case $mode in
    late)
        if wait_line '^mod: ' 90; then
            mon "device_del stickdev"
            sleep "$RETURN_SECS"
            mon "device_add usb-storage,id=stickdev,bus=xh1.0,drive=stick"
        else
            echo "  (no kernel line seen)"
        fi ;;
    gone)
        wait_line '^mod: ' 90 && mon "device_del stickdev" ;;
    esac
    wait_line 'osum: mount=' "$BOOT_SECS"
    sleep 3
    echo "== $name: $(grep -a 'rootsel: ' "$D/ser.txt" | tr '\n' '|' | cut -c1-600)"
}

stop() {
    if [ -n "${SAVE_DIR:-}" ]; then
        cp "$D/ser.txt" "$SAVE_DIR/$1-ser.txt"; cp "$D/mon.log" "$SAVE_DIR/$1-mon.txt" 2>/dev/null
    fi
    mon "quit"; sleep 1; kill $QP 2>/dev/null; wait $QP 2>/dev/null; QP=
}
mounted() { grep -aq 'osum: mount=1' "$D/ser.txt"; }
saw() { grep -aq "$1" "$D/ser.txt"; }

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
    stop case5
}

case6() {
    echo "== 6. stick never comes back, no RAM copy: message on screen =="
    cp "$STICK_IMG" "$D/nomod.img"
    mcopy -i "$D/nomod.img@@$ESP_OFFSET" ::/osboot.cfg "$D/osboot.cfg"
    python3 -I tools/stickroot/dropmodule.py "$D/osboot.cfg"
    mcopy -o -i "$D/nomod.img@@$ESP_OFFSET" "$D/osboot.cfg" ::/osboot.cfg
    mcopy -i "$D/nomod.img@@$ESP_OFFSET" ::/limine.conf "$D/limine.conf"
    python3 -I tools/stickroot/dropmodule.py "$D/limine.conf"
    mcopy -o -i "$D/nomod.img@@$ESP_OFFSET" "$D/limine.conf" ::/limine.conf
    boot nomod "$D/nomod.img" gone
    saw 'boot partition not found after' && ok "search gave up after the wait" || bad "no give-up line"
    mon "screendump $D/fail.ppm"; sleep 2
    python3 -I -c "from PIL import Image; Image.open('$D/fail.ppm').resize((1600,1200)).save('$D/fail.png')" 2>/dev/null
    if tesseract "$D/fail.png" - 2>/dev/null | grep -qi "No system found"; then ok "screen says: No system found"; else bad "no message on the screen"; fi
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
