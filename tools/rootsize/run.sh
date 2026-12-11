#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
IMG_DIR=${1:?image build dir (usbimg/build.sh output)}
MIN_INODES=${ROOTSIZE_MIN_INODES:-4096}
MIN_PART_MIB=${ROOTSIZE_MIN_PART_MIB:-512}
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

header=$(bash tools/mkfsfi/mkfs.sh list "$IMG_DIR/root.img" 2>/dev/null | head -1)
inodes=$(printf '%s\n' "$header" | tr ' ' '\n' | grep '^inodes=' | head -1 | cut -d= -f2 | cut -d/ -f2)
[ -n "$inodes" ] && [ "$inodes" -ge "$MIN_INODES" ] && ok "root inodes $inodes >= $MIN_INODES" || bad "root inodes '${inodes:-none}' < $MIN_INODES"

img=$(ls "$IMG_DIR"/*-usb.img 2>/dev/null | head -1)
[ -n "$img" ] || { bad "no image in $IMG_DIR"; echo "ROOTSIZE: $pass passed, $fail failed"; exit 1; }
part_sectors=$(sgdisk --info=2 "$img" 2>/dev/null | grep -oE 'Partition size: [0-9]+' | grep -oE '[0-9]+')
part_mib=$(( ${part_sectors:-0} / 2048 ))
[ "$part_mib" -ge "$MIN_PART_MIB" ] && ok "root partition ${part_mib} MiB >= $MIN_PART_MIB" || bad "root partition ${part_mib} MiB < $MIN_PART_MIB"

if [ -n "${ROOTSIZE_GROWN:-}" ]; then
    gheader=$(bash tools/mkfsfi/mkfs.sh list "$ROOTSIZE_GROWN" 2>/dev/null | head -1)
    gblocks=$(printf '%s\n' "$gheader" | tr ' ' '\n' | grep '^blocks=' | head -1 | cut -d= -f2)
    [ -n "$gblocks" ] && [ "$gblocks" -ge $(( MIN_PART_MIB * 2048 * 9 / 10 )) ] && ok "after the first boot the file system grew to $gblocks blocks" || bad "file system did not grow: '${gblocks:-none}' blocks"
fi
echo "ROOTSIZE: $pass passed, $fail failed"
[ "$fail" = 0 ]
