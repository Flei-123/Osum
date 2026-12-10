#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   bash tools/gptview/mkwindisk.sh <dir> <gap MiB>
# HP layout (mkhp.sh) with a FAT32 ESP that carries a fake Windows boot manager and a foreign fallback loader;
# writes <dir>/disk.img. Callers check that the installer leaves both files byte-identical.
set -uo pipefail
D=${1:?output dir}
GAP_MIB=${2:?gap MiB}
ESP_START=2048
ESP_SECT=409600
cd "$(dirname "$0")/../.."
mkdir -p "$D"
bash tools/gptview/mkhp.sh "$D" "$GAP_MIB" || exit 1
dd if=/dev/zero of="$D/esp.part" bs=512 count="$ESP_SECT" status=none
mkfs.vfat -F 32 -s 1 -S 512 -n SYSTEM "$D/esp.part" >/dev/null || exit 1
mmd -i "$D/esp.part" ::/EFI ::/EFI/Microsoft ::/EFI/Microsoft/Boot ::/EFI/Boot || exit 1
head -c 2800000 /dev/urandom > "$D/blob"
mcopy -i "$D/esp.part" "$D/blob" ::/EFI/Microsoft/Boot/bootmgfw.efi || exit 1
head -c 900000 /dev/urandom > "$D/blob"
mcopy -i "$D/esp.part" "$D/blob" ::/EFI/Boot/bootx64.efi || exit 1
dd if="$D/esp.part" of="$D/disk.img" bs=512 seek="$ESP_START" conv=notrunc status=none
rm -f "$D/esp.part" "$D/blob"
