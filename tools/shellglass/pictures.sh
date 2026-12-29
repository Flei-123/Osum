#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/shellglass/pictures.sh -- gate "a theme's stylesheet repaints the running shell": one guest boot over a striped
# wallpaper, judged by pixels. SHELLGLASS_OUT=<dir> keeps the pictures.
set -uo pipefail
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
OUT=${SHELLGLASS_OUT:-$T/out}
mkdir -p "$OUT"
cat tools/shellglass/scene.txt tools/shellglass/switch.txt > "$T/script.txt"
python3 -I tools/glasslevel/wallpaper.py "$T/stripes.png" || exit 1
DESIGNBUILD="$T/build" bash tools/shellglass/boot.sh "$PWD" "$OUT" "$T/script.txt" mode=dark xfile="/etc/wallpaper=$T/stripes.png"
[ -s "$OUT/22-broken-control.ppm" ] || { echo "FAIL the boot gave no pictures"; tail -20 "$OUT/boot.log"; exit 1; }
python3 -I tools/shellglass/judge.py "$OUT" | tee "$T/judge.log"
[ -s "$T/judge.log" ] && ! grep -q '^FAIL' "$T/judge.log"
