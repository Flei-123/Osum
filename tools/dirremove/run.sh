#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `dirremove`: `rm -rf` empties a directory in one pass on every writable file system (OFS, FAT32, exFAT, ext4, /dev/shm).
#   bash tools/dirremove/run.sh [kernel.mb]     a kernel with positions that count live entries turns it red
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin DIRREMOVE
. tools/lib/qemu.sh
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
FILES=300
SHM_FILES=40
PART_MIB=48
FIRST_LBA=2048
PROGS="sh echo mkdir mount umount"
W=$(mktemp -d)
trap 'rm -rf "$W"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
empty_image() { dd if=/dev/null of="$1" bs=1M seek="$2" status=none; }

for tool in mkfs.fat mkfs.exfat mkfs.ext4 sfdisk musl-gcc qemu-system-x86_64; do
    command -v "$tool" > /dev/null 2>&1 || { summary_note "skipped, $tool missing"; exit 0; }
done

KERNEL=${1:-}
if [ -z "$KERNEL" ]; then
    KERNEL=$W/k.mb
    bash tools/build-kernel.sh "$KERNEL" --stufe 0 > "$W/build.log" 2>&1 || { tail -15 "$W/build.log"; exit 1; }
fi
bash tools/sync/build.sh "$W/bin" 0 $PROGS || exit 1
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$W/rmscan" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/dirremove/rmscan.c || exit 1

sectors=$((PART_MIB * 2048))
empty_image "$W/disk.img" $((PART_MIB * 3 + 2))
{ echo 'label: dos'; for i in 0 1 2; do echo "start=$((FIRST_LBA + i * sectors)), size=$sectors"; done; } \
    | sfdisk "$W/disk.img" > /dev/null 2>&1 || { bad "partition table"; exit 1; }
index=0
for make in "mkfs.fat -F 32 -s 1" "mkfs.exfat -c 4096" "mkfs.ext4 -q -F -O ^metadata_csum,^64bit,^has_journal -I 256"; do
    empty_image "$W/part.img" "$PART_MIB"
    $make "$W/part.img" > "$W/mkfs.log" 2>&1 || { bad "$make"; tail -3 "$W/mkfs.log"; exit 1; }
    dd if="$W/part.img" of="$W/disk.img" bs=1M seek=$((1 + index * PART_MIB)) conv=notrunc,sparse status=none
    rm -f "$W/part.img"
    index=$((index + 1))
done

{
    echo 'echo "unlock hdb" > /dev/wlock'
    echo "mkdir /many"
    echo "/bin/rmscan /many $FILES"
    echo "/bin/rmscan /dev/shm $SHM_FILES"
    index=1
    for fs in fat32 exfat ext4; do
        echo "mkdir /mnt/$fs"
        echo "mount /dev/hdb$index /mnt/$fs $fs"
        echo "mkdir /mnt/$fs/many"
        echo "/bin/rmscan /mnt/$fs/many $FILES"
        echo "umount /mnt/$fs"
        index=$((index + 1))
    done
} > "$W/s.sh"
args=("/bin/rmscan=$W/rmscan" "/t/s.sh=$W/s.sh")
for program in $PROGS; do args+=("/bin/$program=$W/bin/$program.elf"); done
bash tools/mkfsfi/mkfs.sh build "$W/root.img" 40000 --v3 --inodes=2048 /bin/ /proc/ /dev/ /mnt/ /t/ "${args[@]}" > "$W/mkfs.log" 2>&1 \
    || { tail -3 "$W/mkfs.log"; exit 1; }

accel=""; [ "$OSUM_QEMU_ACCEL" = kvm ] && accel="-cpu host"
timeout "${DIRREMOVE_TIMEOUT:-600}" $QEMU_X86 $accel -kernel "$KERNEL" -m 512 \
    -append "osum nokbd vfs script=sh /t/s.sh;exit" -serial "file:$W/serial" -display none -no-reboot \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
    -drive "file=$W/root.img,format=raw,if=ide,index=0" -drive "file=$W/disk.img,format=raw,if=ide,index=1" > /dev/null 2>&1
code=$?
[ "$code" = 21 ] && ok "the guest finished" || bad "the guest ended with $code"
tr -d '\r\000' < "$W/serial" > "$W/clean"
expect() { # <directory> <files>
    local line
    line=$(grep -a "RMSCAN $1 " "$W/clean" | tail -1)
    [[ $line == *"made=$2 removed=$2 left=0"* ]] && ok "$1: one pass removes all $2 files" || bad "$1: '${line:-no result}'"
}
expect /many "$FILES"
expect /dev/shm "$SHM_FILES"
for fs in fat32 exfat ext4; do expect "/mnt/$fs/many" "$FILES"; done
[ "$fail" = 0 ] || tail -25 "$W/clean" | sed 's/^/        /'
summary_emit "$pass" "$fail" 6
