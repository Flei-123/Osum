#!/usr/bin/env bash
set -uo pipefail
OUT=${1:?output dir}
ESP_START=2048
ESP_SECT=69632
NTFS_START=$((ESP_START + ESP_SECT))
NTFS_SECT=409600
NTFS_END=$((NTFS_START + NTFS_SECT - 1))
DISK_SECT=$((NTFS_END + 1 + 2048))
mksparse() {
    python3 -I - "$1" "$2" <<'PY'
import sys
f = open(sys.argv[1], 'wb'); f.seek(int(sys.argv[2]) * 512 - 1); f.write(b'\0'); f.close()
PY
}
mkdir -p "$OUT/files"
head -c 3000000 /dev/urandom > "$OUT/files/a.bin"
head -c 777 /dev/urandom > "$OUT/files/b.bin"
for i in $(seq 1 20); do head -c $((i * 913)) /dev/urandom > "$OUT/files/f$i.dat"; done
mksparse "$OUT/ntfs.part" "$NTFS_SECT"
mkntfs -F -q -s 512 -c 4096 "$OUT/ntfs.part" > /dev/null 2>&1 || exit 1
for f in "$OUT"/files/*; do ntfscp -f "$OUT/ntfs.part" "$f" "/$(basename "$f")" > /dev/null 2>&1 || exit 1; done
mksparse "$OUT/foreign.img" "$DISK_SECT"
sgdisk -o "$OUT/foreign.img" > /dev/null 2>&1
sgdisk -n "1:$ESP_START:$((ESP_START + ESP_SECT - 1))" -t 1:EF00 -c 1:"EFI System Partition" "$OUT/foreign.img" > /dev/null 2>&1
sgdisk -n "2:$NTFS_START:$NTFS_END" -t 2:0700 -c 2:"Basic data partition" "$OUT/foreign.img" > /dev/null 2>&1
dd if=/dev/zero of="$OUT/esp.part" bs=512 count="$ESP_SECT" status=none
mkfs.vfat -F 32 -n SYSTEM "$OUT/esp.part" > /dev/null 2>&1
mmd -i "$OUT/esp.part" ::/EFI ::/EFI/Microsoft ::/EFI/Microsoft/Boot > /dev/null 2>&1
printf 'FOREIGN BOOT MANAGER PLACEHOLDER\n' > "$OUT/bootmgfw.efi"
mcopy -o -i "$OUT/esp.part" "$OUT/bootmgfw.efi" ::/EFI/Microsoft/Boot/bootmgfw.efi
dd if="$OUT/esp.part" of="$OUT/foreign.img" bs=512 seek="$ESP_START" conv=notrunc status=none
dd if="$OUT/ntfs.part" of="$OUT/foreign.img" bs=512 seek="$NTFS_START" conv=notrunc status=none
rm -f "$OUT/esp.part"
sgdisk -v "$OUT/foreign.img" | grep -q 'No problems found'
