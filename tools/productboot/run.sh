#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Product kernel boot gate: a stick with the product kernel (build-kernel.sh --product) must boot under
# OVMF (q35, SMP 4, xHCI usb-storage, 1920x1080) to the desktop with the wallpaper painted.
# Counter-proof: the same stick with a kernel built with OSUM_BOOTTESTS=off (empty self-test twins) must fail.
# Env: STICK_IMG = existing stick image (default: build one with IMAGE_PROFILE=public, autologin root),
#      KERNEL = prebuilt product osum.mb, BAD_KERNEL = prebuilt stubbed osum.mb, KEEP=1 keeps the work directory.
# Heavy: run through `heavy bash tools/productboot/run.sh`.
set -u
cd "$(dirname "$0")/../.."
. tools/lib/brand-env.sh
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
D=$(mktemp -d)
[ -n "${KEEP:-}" ] || trap 'rm -rf "$D"' EXIT
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
[ -f "$OVMF_CODE" ] && [ -f "$OVMF_VARS" ] || { echo "PRODUCTBOOT: OVMF firmware missing"; exit 1; }
ESP_OFFSET=$((2048*512))
BOOT_SECS=${BOOT_SECS:-90}
SETTLE_SECS=15

if [ -n "${STICK_IMG:-}" ]; then
    cp "$STICK_IMG" "$D/stick.img"
else
    IMAGE_PROFILE=public bash tools/usbimg/build.sh "$D/build" > "$D/build.txt" 2>&1 || { tail -5 "$D/build.txt"; echo "PRODUCTBOOT: stick build failed"; exit 1; }
    mv "$D/build/${BRAND_FILE}-usb.img" "$D/stick.img"
fi

kernel() { # out env-value prebuilt
    if [ -n "$3" ]; then cp "$3" "$1"; return; fi
    OSUM_BOOTTESTS=$2 bash tools/build-kernel.sh "$1" --stufe 0 --product > "$1.txt" 2>&1 \
        || { tail -5 "$1.txt"; echo "PRODUCTBOOT: kernel build failed ($2)"; exit 1; }
}
kernel "$D/good.mb" on "${KERNEL:-}"
kernel "$D/bad.mb" off "${BAD_KERNEL:-}"

boot() { # name kernel
    local name=$1
    cp "$D/stick.img" "$D/$name.img"
    mcopy -i "$D/$name.img@@$ESP_OFFSET" -o "$2" ::osum.mb || { echo "PRODUCTBOOT: mcopy kernel"; exit 1; }
    cp "$OVMF_VARS" "$D/$name.vars"
    local kvm=(); [ -w /dev/kvm ] && kvm=(-accel kvm -cpu host)
    qemu-system-x86_64 "${kvm[@]}" -machine q35 -m 4096 -smp 4 \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,unit=1,file=$D/$name.vars" \
        -drive "file=$D/$name.img,format=raw,if=none,id=stick" -device qemu-xhci -device usb-storage,drive=stick,bootindex=0 \
        -device usb-kbd -device usb-tablet -vga none -device VGA,xres=1920,yres=1080,vgamem_mb=64 \
        -serial "file:$D/$name.txt" -display none -no-reboot \
        -monitor "unix:$D/$name.mon,server,nowait" -pidfile "$D/$name.pid" &
    local i=0
    while [ $i -lt $((BOOT_SECS*5)) ] && ! grep -aq "glogin: desktop" "$D/$name.txt" 2>/dev/null; do
        sleep 0.2; i=$((i+1))
    done
    sleep "$SETTLE_SECS"
    echo "screendump $D/$name.ppm" | socat -t10 - "UNIX-CONNECT:$D/$name.mon" > /dev/null
    sleep 2
    kill "$(cat "$D/$name.pid" 2>/dev/null)" 2>/dev/null; wait 2>/dev/null
    rm -f "$D/$name.img" "$D/$name.vars"
}

echo "== product kernel (real boot self-tests) =="
boot good "$D/good.mb"
grep -aq "glogin: desktop" "$D/good.txt" && ok "desktop started" || bad "desktop not started"
python3 tools/productboot/wallpaper.py "$D/good.ppm" && ok "wallpaper painted" || bad "wallpaper not painted"
# testsched.clock/ticks enable interrupts; a kernel without them runs on a handful of IRQs (guest log: irq=4 vs 239).
last_irq() { grep -a '^osum ' "$1" | tail -n 1 | sed -n 's/.* irq=\([0-9]*\).*/\1/p'; }
MIN_IRQS=100
irq=$(last_irq "$D/good.txt")
[ "${irq:-0}" -ge "$MIN_IRQS" ] && ok "interrupts running (irq=$irq)" || bad "too few interrupts (irq=${irq:-none})"

echo "== counter-proof: OSUM_BOOTTESTS=off =="
boot stub "$D/bad.mb"
# Since the deskicons landing (d8dd2e06f..) the stubbed kernel still paints one wallpaper frame, so the
# counter-proof is the missing interrupts, not a blank screen.
irq=$(last_irq "$D/stub.txt")
[ "${irq:-0}" -lt "$MIN_IRQS" ] && ok "stubbed kernel: interrupts dead (irq=${irq:-none})" || bad "stubbed kernel still gets interrupts (irq=$irq)"

echo "PRODUCTBOOT: $pass ok, $fail failed"
[ "$fail" = 0 ]
