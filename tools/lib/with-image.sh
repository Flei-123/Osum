#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/lib/with-image.sh <dir|img> <gate.sh> -- build a test image, then run a gate that takes it as its argument
# (dir: the build directory, img: the USB image inside). Image flags (UITRACE, ODB, ...) come from the environment.
set -uo pipefail
cd "$(dirname "$0")/../.."
MODE=${1:?dir or img}; GATE=${2:?gate script}
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
bash tools/usbimg/build.sh "$D/b" > "$D/build.log" 2>&1 || { echo "FAIL  image build"; tail -20 "$D/build.log"; exit 1; }
case $MODE in
    dir) bash "$GATE" "$D/b" ;;
    img) IMG=$(ls "$D"/b/*-usb.img | head -1); bash "$GATE" "$IMG" ;;
    *) echo "unknown mode: $MODE" >&2; exit 2 ;;
esac
