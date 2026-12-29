#!/usr/bin/env bash
# libspecs.sh <entry.fi> <dest dir in the image>: mkfs specs (folders first) for the toolchain library files the
# entry needs, so that a compiler inside a guest image sees the same imports as the one on the host.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/tools/lib/firnenv.sh"
dest=${2%/}
files=$(bash "$root/tools/selfhost/closure.sh" "$1" | sed -n "s|^$FIRN_TOOLCHAIN/lib/||p" | sort -u)
while read -r rel; do
    dir=$(dirname "$dest/$rel")
    while [[ $dir != / ]]; do printf '%s/\n' "$dir"; dir=$(dirname "$dir"); done
done <<< "$files" | sort -u
while read -r rel; do printf '%s/%s=%s/lib/%s\n' "$dest" "$rel" "$FIRN_TOOLCHAIN" "$rel"; done <<< "$files"
