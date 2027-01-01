#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/windrive/mkdisk.sh <dir> -- the test disk of the windrive gates, shaped like a Surface: EFI, MSR, an NTFS
# volume, a BitLocker volume (xts-aes-128, made from a real Windows image) and a recovery partition.
# Leaves disk.img, exp/ and exp-locked/ (expected files), images.tar.xz, bitlk/ and oracle in <dir>.
# Exit: 0 built, 2 skipped (reason printed), 1 failed.
set -uo pipefail
cd "$(dirname "$0")/../.."
W=${1:?usage: mkdisk.sh <dir>}
mkdir -p "$W"
. tools/lib/firnenv.sh
export FIRNLIB="$PWD/lib"
. tools/windrive/images.sh
MANY=${MANY:-10500}
die() { echo "mkdisk: $1"; exit "${2:-1}"; }
for t in mkntfs sfdisk curl gcc python3; do command -v "$t" >/dev/null 2>&1 || die "$t missing" 2; done
[ -f /usr/include/ntfs-3g/volume.h ] || die "libntfs-3g headers missing" 2
python3 -c 'import cryptography' 2>/dev/null || die "python cryptography missing" 2
curl -sS -m 60 -o "$W/images.tar.xz" "$IMAGES_URL" || die "test images not reachable" 2
mkdir -p "$W/bitlk" && tar -xJf "$W/images.tar.xz" -C "$W/bitlk"
I="$W/bitlk/bitlk-images"
"$FIRNC" --profile=app tools/windrive/bitlk_oracle.fi -o "$W/oracle" || die "oracle does not compile"
gcc -O2 -w tools/windrive/mkvol.c -lntfs-3g -o "$W/mkvol" || die "mkvol does not compile"
blank() { dd if=/dev/zero of="$1" bs=1M count=0 seek="$2" status=none; }
mkdir -p "$W/exp" "$W/exp-locked"
blank "$W/win.ntfs" 200; mkntfs -q -F -Q -L Windows "$W/win.ntfs" >/dev/null 2>&1
"$W/mkvol" "$W/win.ntfs" "$MANY" "$W/exp" || die "cannot fill the NTFS volume"
blank "$W/small.ntfs" 32; mkntfs -q -F -Q -L Secret "$W/small.ntfs" >/dev/null 2>&1
"$W/mkvol" "$W/small.ntfs" 0 "$W/exp-locked" || die "cannot fill the small volume"
real="$I/bitlk-aes-xts-128.img"
RP=$(field aes-xts-128 RP)
eval "$("$W/oracle" "$real" recovery "$RP" -key | grep '^key=')"
python3 -I tools/windrive/mkbitlk.py "$real" "$W/small.ntfs" "$W/locked.img" "$key" "$header_offset" "$header_bytes" \
    || die "cannot build the BitLocker volume"
blank "$W/disk.img" 320
sfdisk -q "$W/disk.img" >/dev/null <<'PARTS' || die "partition table"
label: gpt
start=2048, size=512KiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
start=3072, size=512KiB, type=E3C9E316-0B5C-4DB8-817D-F92DF00215AE
start=4096, size=200MiB, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
size=100MiB, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
size=4MiB, type=DE94BBA4-06D1-4D40-A16A-BFD50179D6AC
PARTS
dd if="$W/win.ntfs" of="$W/disk.img" bs=1M seek=2 conv=notrunc status=none
dd if="$W/locked.img" of="$W/disk.img" bs=1M seek=202 conv=notrunc status=none

