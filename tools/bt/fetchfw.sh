#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Downloads the pinned Intel Bluetooth firmware from linux-firmware into the cache used by tools/usbimg/btfw.sh.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${1:-${BT_FW_DIR:-/root/fw-cache/bt}}"
BASE=https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain
mkdir -p "$CACHE"
rc=0
while IFS=$'\t' read -r name pin path; do
    [ -n "$name" ] || continue
    tmp=$(mktemp "$CACHE/.fetch.XXXXXX")
    if curl -fsS -o "$tmp" "$BASE/$path" && [ "$(sha256sum "$tmp" | cut -d' ' -f1)" = "$pin" ]; then
        mv "$tmp" "$CACHE/$name"
        echo "fetchfw: $name ok"
    else
        rm -f "$tmp"
        echo "fetchfw: $name failed or pin mismatch" >&2
        rc=1
    fi
done < "$HERE/tools/usbimg/btfw.tsv"
exit $rc
