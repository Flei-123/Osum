#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/ota/stage-firmware.sh <extra-dir>
#   Stages the pinned Intel Bluetooth + WLAN + display DMC firmware (same pins and caches as the stick image) under <extra-dir>/lib/firmware/...
#   so the OTA dev feed delivers them as absolute-path overlay files. A missing or mismatching cache file is skipped with a note
#   (the stick builder behaves the same); the feed then simply carries less.
set -euo pipefail
cd "$(dirname "$0")/../.."
EXTRA=${1:?usage: stage-firmware.sh <extra-dir>}
count=0
while IFS='=' read -r dest src; do
    [ -n "$dest" ] || continue
    mkdir -p "$EXTRA/$(dirname "${dest#/}")"
    cp "$src" "$EXTRA/${dest#/}"
    echo "stage-firmware: $dest"
    count=$((count + 1))
done < <(bash tools/usbimg/btfw.sh; bash tools/usbimg/wlanfw.sh; bash tools/usbimg/dmcfw.sh)
echo "stage-firmware: $count file(s)"
