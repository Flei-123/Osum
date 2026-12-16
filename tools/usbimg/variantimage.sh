#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Copies a stick image and rewrites the cmdline of its default entry (ramroot|phases|minimal) in the ESP osboot.cfg.
#   bash variantimage.sh <src.img> <ramroot|phases|minimal> <dst.img>
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${1:?source image}
VARIANT=${2:?variant}
DST=${3:?destination image}
ESP_OFFSET_BYTES=1048576
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cp --reflink=auto "$SRC" "$DST"
mcopy -i "$DST@@$ESP_OFFSET_BYTES" ::/osboot.cfg "$WORK/osboot.cfg"
python3 -I "$HERE/defaultvariant.py" "$WORK/osboot.cfg" "$VARIANT"
mcopy -o -i "$DST@@$ESP_OFFSET_BYTES" "$WORK/osboot.cfg" ::/osboot.cfg
