#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/windrive/fuzz.sh -- damaged NTFS and BitLocker volumes must never take the kernel down.
#
#   /root/jarvis/bin/heavy bash tools/windrive/fuzz.sh [workdir]      (FIRST=<first seed> SEEDS=<count>)
#
# Each seed damages a fresh copy of the test disk (damage.py), then the guest opens both drives and walks them.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/qemu.sh
export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh >/dev/null 2>&1
. tools/windrive/images.sh
. tools/windrive/guest.sh
FIRST=${FIRST:-1}
SEEDS=${SEEDS:-24}
MANY=${MANY:-10500}
if [ -n "${1:-}" ]; then W=$1; mkdir -p "$W"; else W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; fi

[ -f "$W/disk.img" ] || bash tools/windrive/mkdisk.sh "$W" || { echo "WINDRIVE-FUZZ: skipped"; exit 0; }
[ -f "$W/root.img" ] || build_guest || { echo "WINDRIVE-FUZZ: guest build failed"; exit 1; }
RP=$(field aes-xts-128 RP)
passed=0; failed=0; walked=0
for ((seed = FIRST; seed < FIRST + SEEDS; seed++)); do
    cp --sparse=always "$W/disk.img" "$W/damaged.img"
    python3 -I tools/windrive/damage.py "$W/damaged.img" "$seed"
    BOOT_SECONDS=120 boot fuzz "$W/damaged.img" "fuzz $RP"
    if grep -aq '^wt: done = 1' "$W/fuzz.txt" && ! grep -aqiE 'panic|kernel fault|triple' "$W/fuzz.txt"; then
        passed=$((passed + 1))
        grep -aq '^wt: fuzz-' "$W/fuzz.txt" && walked=$((walked + 1))
    else
        failed=$((failed + 1))
        cp "$W/fuzz.txt" "$W/fuzz-$seed.txt"
        echo "  FAIL  seed $seed (serial output kept: $W/fuzz-$seed.txt)"
    fi
done
rm -f "$W/damaged.img"
echo "WINDRIVE-FUZZ: $passed ok, $failed failed ($walked seeds got a drive open and walked it)"
[ "$failed" = 0 ] && [ "$walked" != 0 ]
