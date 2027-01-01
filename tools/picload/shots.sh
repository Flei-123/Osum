#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/picload/shots.sh <out folder> -- photo sized pictures in the viewer window in QEMU (512 MiB guest):
# screenshots and the decode times from the serial log. A look, not a gate.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
OUT=${1:?usage: shots.sh <out folder>}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$OUT"
python3 -I tools/picload/mkpictures.py "$T/img" || exit 1

FILES=()
put() { for d in data users/tester; do FILES+=("xfile=/$d/$1=$T/img/$2"); done; }
put a-large.png big.png
put b-12mp.jpg p12-turned.jpg
put c-50mp.jpg p50.jpg
put y-broken.jpg broken.jpg
put z-huge.png too-many-pixels.png

PROGS="desktop taskbar settings launcher explorer sh echo ls cat viewer orientbus act mediad"
export DESIGNBUILD="$T/build" EH_DISK_BLOCKS=327680
bash tools/design/eh6.sh "$T/o" res=1280x800 accel=kvm usb=nein mode=light progs="$PROGS" lang=en tafel=nein uiscale=1 \
    "${FILES[@]}" drehbuch=tools/picload/walk.txt > "$T/o.log" 2>&1 < /dev/null
cp "$T/o"/*.ppm "$T/o/serial.txt" "$T/o/fahren.log" "$T/o.log" "$OUT/" 2>/dev/null
grep -aE "viewer: (decoded|image|refused|failed)" "$T/o/serial.txt"
