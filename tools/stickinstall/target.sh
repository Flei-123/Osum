#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Reads files from the Osum root partition of an installed disk image (sourced by run.sh).
FIRST_ROOT_PART=2
LAST_ROOT_PART=6

target_root_partition() { # disk image, out file; succeeds when the partition holds /etc/passwd
    local img=$1 out=$2 p start end listing
    for p in $(seq "$FIRST_ROOT_PART" "$LAST_ROOT_PART"); do
        start=$(sgdisk -i "$p" "$img" 2> /dev/null | awk '/First sector/ {print $3}')
        end=$(sgdisk -i "$p" "$img" 2> /dev/null | awk '/Last sector/ {print $3}')
        [ -n "$start" ] || continue
        dd if="$img" of="$out" bs=512 skip="$start" count=$((end - start + 1)) status=none 2> /dev/null
        listing=$(target_list "$out")
        grep -q '^/etc/passwd ' <<< "$listing" && return 0
    done
    rm -f "$out"
    return 1
}

target_list() { bash tools/mkfsfi/mkfs.sh list "$1" 2> /dev/null; }

target_file() { # root partition file, path
    bash tools/mkfsfi/mkfs.sh cat "$1" "$2" 2> /dev/null
}
