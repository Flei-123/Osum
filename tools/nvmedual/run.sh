#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/nvmedual/run.sh -- dual boot install beside Windows on a QEMU NVMe disk (Surface layout: the ESP is
# /dev/nvme0pN, the old installer named it /dev/nvme0N and the boot loader step failed with ENODEV).
# After the install the shared ESP must hold EFI/<slug>/osum.mb (byte-equal to the image), EFI/<slug>/BOOTX64.EFI
# and \osboot.cfg, while bootmgfw.efi and the fallback EFI/Boot/bootx64.efi stay byte-identical.
# Counter-proof: the build before the NVMe partition-name fix (NVMEDUAL_OLD_REF) does not finish on the same disk.
# Run under heavy: /root/jarvis/bin/heavy bash tools/nvmedual/run.sh   (NEW=/OLD=<usbimg build dir> reuse builds)
set -uo pipefail
cd "$(dirname "$0")/../.."
export BOOT_KERNEL_COPY=1
. tools/lib/qemu.sh
for t in sgdisk mkntfs mkfs.vfat mcopy mmd python3 sha256sum; do
    command -v "$t" >/dev/null 2>&1 || { echo "NVMEDUAL: $t missing"; exit 1; }
done
OUT=$(mktemp -d); QP=""
trap 'summary_guard; kill $QP 2>/dev/null; rm -rf "$OUT"' EXIT
. tools/lib/summary.sh; summary_begin NVMEDUAL
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/firnenv.sh
. tools/lib/oldtree.sh
ESP_START=2048
ESP_SECT=409600
GAP_MIB=256
SLUG=${BRAND_SLUG:-osum}
WIN_FILES="::/EFI/Microsoft/Boot/bootmgfw.efi ::/EFI/Boot/bootx64.efi"

build() {
    mkdir -p "$2"
    ( cd "$1" && bash tools/usbimg/build.sh "$2" > "$2.log" 2>&1 )
}

# HP layout (ESP, MSR, NTFS, Recovery) with a free gap behind; the ESP carries a Windows boot manager and a
# foreign fallback loader that the installer must leave alone.
make_disk() {
    local d=$1
    mkdir -p "$d"
    bash tools/gptview/mkhp.sh "$d" "$GAP_MIB" || return 1
    dd if=/dev/zero of="$d/esp.part" bs=512 count="$ESP_SECT" status=none
    mkfs.vfat -F 32 -s 1 -S 512 -n SYSTEM "$d/esp.part" >/dev/null || return 1
    mmd -i "$d/esp.part" ::/EFI ::/EFI/Microsoft ::/EFI/Microsoft/Boot ::/EFI/Boot
    head -c 2800000 /dev/urandom > "$d/blob"
    mcopy -i "$d/esp.part" "$d/blob" ::/EFI/Microsoft/Boot/bootmgfw.efi
    head -c 900000 /dev/urandom > "$d/blob"
    mcopy -i "$d/esp.part" "$d/blob" ::/EFI/Boot/bootx64.efi
    dd if="$d/esp.part" of="$d/disk.img" bs=512 seek="$ESP_START" conv=notrunc status=none
    rm -f "$d/esp.part" "$d/blob"
}

esp_sum() { MTOOLS_SKIP_CHECK=1 mtype -i "$1@@$((ESP_START * 512))" "$2" 2>/dev/null | sha256sum | cut -d' ' -f1; }
esp_has() { MTOOLS_SKIP_CHECK=1 mdir -i "$1@@$((ESP_START * 512))" "$2" >/dev/null 2>&1; }

# $4 = wait limit in seconds; the counter-proof build hangs in the copy step, so it gets a shorter bound.
install_nvme() {
    local bau=$1 disk=$2 ser=$3 limit=$4
    : > "$ser"
    timeout 2400 $QEMU_X86 -m 512 -kernel "$bau/osum.mb" -initrd "$bau/root.img" \
        -append "modfs osum vfs gfx wm wig wmhold wmdauer wighalt=1800 nokbd nosched noproc nofs lang=en uiscale=1 wigapp=/bin/installer,now,beside,account=gate,password=gatepw1" \
        -serial "file:$ser" -display none -no-reboot -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
        -drive "file=$disk,format=raw,if=none,id=nv0" -device nvme,drive=nv0,serial=nvmedual > "$ser.qemu" 2>&1 &
    QP=$!
    local i=0
    while [ $i -lt $((limit * 2)) ]; do
        tr -d '\000' < "$ser" 2>/dev/null | grep -aq '^installer: \(done\|ERROR\|BESIDE_NO\)' && break
        kill -0 "$QP" 2>/dev/null || break
        sleep 0.5; i=$((i + 1))
    done
    sleep 3
    kill $QP 2>/dev/null; wait $QP 2>/dev/null; QP=""
}

NEW_WAIT_S=2300
# The fixed build finishes in about 5 min on a loaded host; the old one would spin for the full timeout.
OLD_WAIT_S=${NVMEDUAL_OLD_WAIT_S:-600}
NEW=${NEW:-$OUT/new}
OLD=${OLD:-$OUT/old}
if [ ! -f "$NEW/osum.mb" ]; then build "$PWD" "$NEW" || { echo "NVMEDUAL: build failed"; tail -n 5 "$NEW.log"; exit 1; }; fi
if [ ! -f "$OLD/osum.mb" ]; then
    mkdir -p "$OUT/oldsrc"
    old_tree "${NVMEDUAL_OLD_REF:-cb923f03a}" "$OUT/oldsrc"
    firnenv_prepare_old_tree "$OUT/oldsrc"
    build "$OUT/oldsrc" "$OLD" || { echo "NVMEDUAL: old build failed"; tail -n 5 "$OLD.log"; exit 1; }
fi

echo "== 1. install beside Windows on NVMe =="
make_disk "$OUT/d" && ok "HP-like NVMe disk with Windows ESP and ${GAP_MIB} MiB gap" || { bad "disk"; summary_emit "$pass" "$fail"; exit 1; }
cp "$OUT/d/disk.img" "$OUT/old.img"
declare -A WIN_SUM
for f in $WIN_FILES; do WIN_SUM[$f]=$(esp_sum "$OUT/d/disk.img" "$f"); done
install_nvme "$NEW" "$OUT/d/disk.img" "$OUT/s1.txt" "$NEW_WAIT_S"
tr -d '\000' < "$OUT/s1.txt" | grep -a '^installer: \(esp=\|step\|done\|ERROR\|reason\)' | tail -n 8 | sed 's/^/        /'
tr -d '\000' < "$OUT/s1.txt" | grep -aq '^installer: done' && ok "installer reports done" || bad "installer did not finish"
tr -d '\000' < "$OUT/s1.txt" | grep -aq '^installer: esp=/dev/nvme0p1' && ok "ESP addressed as /dev/nvme0p1" || bad "ESP name is not /dev/nvme0p1"
esp_has "$OUT/d/disk.img" "::/EFI/$SLUG/osum.mb" && ok "ESP: EFI/$SLUG/osum.mb" || bad "ESP: EFI/$SLUG/osum.mb missing"
[ "$(esp_sum "$OUT/d/disk.img" "::/EFI/$SLUG/osum.mb")" = "$(sha256sum < "$NEW/osum.mb" | cut -d' ' -f1)" ] \
    && ok "ESP kernel byte-equal to the image kernel" || bad "ESP kernel differs from the image kernel"
esp_has "$OUT/d/disk.img" "::/EFI/$SLUG/BOOTX64.EFI" && ok "ESP: EFI/$SLUG/BOOTX64.EFI" || bad "ESP: EFI/$SLUG/BOOTX64.EFI missing"
esp_has "$OUT/d/disk.img" "::/osboot.cfg" && ok "ESP: osboot.cfg" || bad "ESP: osboot.cfg missing"
for f in $WIN_FILES; do
    [ "$(esp_sum "$OUT/d/disk.img" "$f")" = "${WIN_SUM[$f]}" ] && ok "ESP: $f byte-identical" || bad "ESP: $f changed"
done
sgdisk -v "$OUT/d/disk.img" 2>&1 | grep -q 'No problems found' && ok "sgdisk -v clean" || bad "sgdisk -v not clean"

echo "== 2. counter-proof: build before the nvme0pN and NVMe write-run fixes (bounded wait) =="
install_nvme "$OLD" "$OUT/old.img" "$OUT/s2.txt" "$OLD_WAIT_S"
tr -d '\000' < "$OUT/s2.txt" | grep -a '^installer: \(esp=\|done\|ERROR\|reason\)' | tail -n 4 | sed 's/^/        /'
tr -d '\000' < "$OUT/s2.txt" | grep -aq '^installer: done' && bad "old build finished (bug not reproduced)" || ok "old build does not finish on NVMe (bug reproduced)"
esp_has "$OUT/old.img" "::/EFI/$SLUG/osum.mb" && bad "old build wrote the ESP kernel" || ok "old build: no kernel on the ESP"

summary_emit "$pass" "$fail"
[ "$fail" = 0 ]
