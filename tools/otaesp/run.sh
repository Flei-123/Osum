#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/otaesp/run.sh -- `ota system esp` on an NVMe disk whose EFI System Partition is partition 2 (Surface Laptop:
# partition 1 is not FAT). The old ota only tried /dev/nvme01, a name the kernel never resolves (ENODEV, see
# kernel/user/espname.fi), so every apply on a Surface ended in "cannot mount the ESP".
# Counter-proof: the build before the fix (OTAESP_OLD_REF) answers "esp: none found" on the same disk.
# Run under heavy: /root/jarvis/bin/heavy bash tools/otaesp/run.sh   (NEW=/OLD=<usbimg build dir> reuse builds)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
for t in sgdisk mkfs.vfat mcopy mmd python3; do
    command -v "$t" >/dev/null 2>&1 || { echo "OTAESP: $t missing"; exit 1; }
done
OUT=$(mktemp -d); QP=""
trap 'summary_guard; kill $QP 2>/dev/null; rm -rf "$OUT"' EXIT
. tools/lib/summary.sh; summary_begin OTAESP
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/firnenv.sh
. tools/lib/oldtree.sh

DISK_MIB=256
DATA_START=2048
DATA_SECT=32768
ESP_START=$((DATA_START + DATA_SECT))
ESP_SECT=131072
WAIT_S=${OTAESP_WAIT_S:-240}
# The old build retries three candidate devices for 10 s each before it gives up.
OLD_WAIT_S=${OTAESP_OLD_WAIT_S:-300}

build() {
    mkdir -p "$2"
    ( cd "$1" && bash tools/usbimg/build.sh "$2" > "$2.log" 2>&1 )
}

# Partition 1: data that is not FAT (a vfat mount of it fails). Partition 2: the ESP with the loader config.
make_disk() {
    local d=$1
    mkdir -p "$d"
    dd if=/dev/zero of="$d/disk.img" bs=1M count=0 seek="$DISK_MIB" status=none || return 1
    sgdisk -o "$d/disk.img" >/dev/null 2>&1
    sgdisk -n "1:$DATA_START:$((DATA_START + DATA_SECT - 1))" -t 1:0700 -c 1:"Basic data partition" "$d/disk.img" >/dev/null 2>&1
    sgdisk -n "2:$ESP_START:$((ESP_START + ESP_SECT - 1))" -t 2:EF00 -c 2:"EFI system partition" "$d/disk.img" >/dev/null 2>&1
    dd if=/dev/zero of="$d/esp.part" bs=512 count="$ESP_SECT" status=none
    mkfs.vfat -F 32 -s 1 -S 512 -n SYSTEM "$d/esp.part" >/dev/null || return 1
    printf 'keywait 0\nentry OrientOS\nkernel /osum.mb\ncmdline otaesp\n' > "$d/osboot.cfg"
    mcopy -i "$d/esp.part" "$d/osboot.cfg" ::osboot.cfg
    dd if="$d/esp.part" of="$d/disk.img" bs=512 seek="$ESP_START" conv=notrunc status=none
    rm -f "$d/esp.part"
}

# $4 = wait limit in seconds; stops as soon as `ota system esp` has printed its verdict.
run_guest() {
    local bau=$1 disk=$2 ser=$3 limit=$4
    : > "$ser"
    timeout 900 $QEMU_X86 -m 512 -kernel "$bau/osum.mb" -initrd "$bau/root.img" \
        -append "modfs osum vfs gfx wm wig wmhold wmdauer wighalt=1800 nokbd nosched noproc nofs lang=en uiscale=1 wigapp=/bin/ota,system,esp" \
        -serial "file:$ser" -display none -no-reboot -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
        -drive "file=$disk,format=raw,if=none,id=nv0" -device nvme,drive=nv0,serial=otaesp > "$ser.qemu" 2>&1 &
    QP=$!
    local i=0
    while [ $i -lt $((limit * 2)) ]; do
        tr -d '\000' < "$ser" 2>/dev/null | grep -aq '^esp: \(none found\|total bytes\|free bytes\)' && break
        kill -0 "$QP" 2>/dev/null || break
        sleep 0.5; i=$((i + 1))
    done
    sleep 2
    kill $QP 2>/dev/null; wait $QP 2>/dev/null; QP=""
}
verdict() { tr -d '\000' < "$1" | grep -a '^esp: ' | sed 's/^/        /'; }

NEW=${NEW:-$OUT/new}
OLD=${OLD:-$OUT/old}
if [ ! -f "$NEW/osum.mb" ]; then build "$PWD" "$NEW" || { echo "OTAESP: build failed"; tail -n 5 "$NEW.log"; exit 1; }; fi
if [ ! -f "$OLD/osum.mb" ]; then
    mkdir -p "$OUT/oldsrc"
    old_tree "${OTAESP_OLD_REF:-b704734d5}" "$OUT/oldsrc"
    firnenv_prepare_old_tree "$OUT/oldsrc"
    build "$OUT/oldsrc" "$OLD" || { echo "OTAESP: old build failed"; tail -n 5 "$OLD.log"; exit 1; }
fi

echo "== 1. ota system esp finds the ESP in partition 2 of an NVMe disk =="
make_disk "$OUT/d" && ok "NVMe disk: partition 1 = data, partition 2 = ESP with osboot.cfg" || { bad "disk"; summary_emit "$pass" "$fail"; exit 1; }
cp "$OUT/d/disk.img" "$OUT/old.img"
run_guest "$NEW" "$OUT/d/disk.img" "$OUT/s1.txt" "$WAIT_S"
verdict "$OUT/s1.txt"
tr -d '\000' < "$OUT/s1.txt" | grep -aq '^esp: mounted' && ok "ESP mounted" || bad "ESP not mounted"
tr -d '\000' < "$OUT/s1.txt" | grep -aq "^esp: osboot.cfg bytes $(stat -c %s "$OUT/d/osboot.cfg")\$" \
    && ok "osboot.cfg of partition 2 read (byte count matches)" || bad "osboot.cfg of the ESP not read"
tr -d '\000' < "$OUT/s1.txt" | grep -aq '^esp: free bytes [0-9]' \
    && ok "free space of the ESP found (disk name derived from nvme0pN)" || bad "free space of the ESP unknown"

echo "== 2. counter-proof: build before the fix cannot mount the ESP =="
run_guest "$OLD" "$OUT/old.img" "$OUT/s2.txt" "$OLD_WAIT_S"
verdict "$OUT/s2.txt"
tr -d '\000' < "$OUT/s2.txt" | grep -aq '^esp: none found' && ok "old build: esp: none found (bug reproduced)" || bad "old build did not fail the way the Surface did"
tr -d '\000' < "$OUT/s2.txt" | grep -aq '^esp: mounted' && bad "old build mounted the ESP" || ok "old build: ESP not mounted"

summary_emit "$pass" "$fail"
[ "$fail" = 0 ]
