#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/bootkernel/run.sh -- the installer copies the kernel from /proc/bootkernel (multiboot module 1, menu line
# `module /osum.mb`) when the live root has no /boot/osum.mb and no stick ESP is reachable (Surface, 10.12.).
# Dual boot install beside Windows from the CLI: the ESP kernel must be byte-equal to the image kernel.
# Counter-proof: the same boot without the kernel module refuses ("kernel image missing"), disk byte-identical.
# Run under heavy: /root/jarvis/bin/heavy bash tools/bootkernel/run.sh   (BAU=<usbimg build dir> reuses a build)
set -uo pipefail
cd "$(dirname "$0")/../.."
# The live image as shipped: no kernel copy inside the root (BOOT_KERNEL_COPY=0, tools/usbimg/build.sh).
export BOOT_KERNEL_COPY=0
. tools/lib/qemu.sh
for t in sgdisk mkfs.vfat mcopy mtype python3 sha256sum; do
    command -v "$t" >/dev/null 2>&1 || { echo "BOOTKERNEL: $t missing"; exit 1; }
done
OUT=$(mktemp -d)
trap 'summary_guard; rm -rf "$OUT"' EXIT
. tools/lib/summary.sh; summary_begin BOOTKERNEL
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/firnenv.sh
ESP_OFFSET=$((2048 * 512))
SLUG=${BRAND_SLUG:-osum}
GAP_MIB=256

# $3 = extra multiboot modules after the root image (comma separated), empty = root image only, like a
# menu entry without `module /osum.mb`.
run_cli() {
    local disk=$1 ser=$2 extra=$3
    local modules="$OUT/root.img"
    [ -n "$extra" ] && modules="$modules,$extra"
    cp -f "$BAU/root.img" "$OUT/root.img"
    # Console target, so init runs the script= command instead of the desktop (same trick as tools/hpnokernel).
    local zblk
    zblk=$(bash tools/mkfsfi/mkfs.sh where "$OUT/root.img" /etc/ziel 2>/dev/null | sed -n 's/.*first=\([0-9]*\).*/\1/p')
    [ -n "$zblk" ] && printf 'kons\n\0\0' | dd of="$OUT/root.img" bs=512 seek="$zblk" conv=notrunc status=none
    timeout 900 $QEMU_X86 -m 2048 -kernel "$BAU/osum.mb" -initrd "$modules" \
        -append "osum vfs nokbd nosched noproc noring3 script=dualcli /dev/hdb --source /dev/hda --yes --name hdb;exit" \
        -serial "file:$ser" -display none -no-reboot \
        -drive "file=$OUT/root.img,format=raw,if=ide,index=0" \
        -drive "file=$disk,format=raw,if=ide,index=1" > "$ser.qemu" 2>&1
    rm -f "$OUT/root.img"
}
esp_sum() { MTOOLS_SKIP_CHECK=1 mtype -i "$1@@$ESP_OFFSET" "$2" 2>/dev/null | sha256sum | cut -d' ' -f1; }
serial_has() { tr -d '\000' < "$1" | grep -aq "$2"; }

BAU=${BAU:-}
if [ -z "$BAU" ]; then
    BAU="$OUT/bau"; mkdir -p "$BAU"
    bash tools/usbimg/build.sh "$BAU" > "$OUT/bau.log" 2>&1 || { echo "build failed"; tail -n 5 "$OUT/bau.log"; exit 1; }
fi
[ -f "$BAU/osum.mb" ] && ok "image built (no /boot/osum.mb in the root)" || { bad "image"; summary_emit "$pass" "$fail"; exit 1; }
KSUM=$(sha256sum < "$BAU/osum.mb" | cut -d' ' -f1)

echo "== 1. kernel handed over as multiboot module =="
bash tools/gptview/mkwindisk.sh "$OUT/d1" "$GAP_MIB" && ok "HP-like disk with Windows ESP and ${GAP_MIB} MiB gap" || { bad "disk"; summary_emit "$pass" "$fail"; exit 1; }
run_cli "$OUT/d1/disk.img" "$OUT/s1.txt" "$BAU/osum.mb"
tr -d '\000' < "$OUT/s1.txt" | grep -a '^dual: \(source\|kernel\|done\|boot\)' | tail -n 5 | sed 's/^/        /'
serial_has "$OUT/s1.txt" '^dual: done' && ok "dual boot install finished" || bad "install did not finish"
serial_has "$OUT/s1.txt" 'kernel image missing' && bad "kernel reported missing although the module was handed over" || ok "no kernel-missing refusal"
[ "$(esp_sum "$OUT/d1/disk.img" "::/EFI/$SLUG/osum.mb")" = "$KSUM" ] && ok "ESP kernel byte-equal to the handed-over image" || bad "ESP kernel missing or different"

echo "== 2. counter-proof: no kernel module =="
bash tools/gptview/mkwindisk.sh "$OUT/d2" "$GAP_MIB" || bad "disk 2"
sum2=$(sha256sum < "$OUT/d2/disk.img" | cut -d' ' -f1)
run_cli "$OUT/d2/disk.img" "$OUT/s2.txt" ""
tr -d '\000' < "$OUT/s2.txt" | grep -a '^dual:' | tail -n 3 | sed 's/^/        /'
serial_has "$OUT/s2.txt" 'dual: kernel image missing' && ok "without the module: refuses, kernel image missing" || bad "no refusal without the module"
[ "$(sha256sum < "$OUT/d2/disk.img" | cut -d' ' -f1)" = "$sum2" ] && ok "without the module: disk byte-identical" || bad "without the module: disk changed"

summary_emit "$pass" "$fail"
[ "$fail" = 0 ]
