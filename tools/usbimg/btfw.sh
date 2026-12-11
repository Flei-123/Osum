#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Prints one "dst=src" image argument per pinned Bluetooth firmware file found in the cache.
# Usage: btfw.sh [cache dir]; cache defaults to /root/fw-cache/bt, fetch with tools/bt/fetchfw.sh.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
CACHE="${1:-${BT_FW_DIR:-/root/fw-cache/bt}}"
while IFS=$'\t' read -r name pin path; do
    [ -n "$name" ] || continue
    file="$CACHE/$name"
    [ -r "$file" ] || { echo "btfw: $name not in $CACHE" >&2; continue; }
    [ "$(sha256sum "$file" | cut -d' ' -f1)" = "$pin" ] || { echo "btfw: $name does not match its pin" >&2; continue; }
    # the linux-firmware path (intel/..., rtl_bt/...) is also the path below /lib/firmware
    echo "/lib/firmware/$path=$file"
done < "$HERE/btfw.tsv"
