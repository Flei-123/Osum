#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate gtktheme: the generated GTK themes match the palette sources; with GTKTHEME_QEMU=1 the CSD Firefox title bar
# takes the dark theme's headerbar colour (WD from prep-firefox.sh in GTKTHEME_WD).
set -uo pipefail
cd "$(dirname "$0")/../.."
python3 -I tools/gtktheme/gen.py check || exit 1
echo "PASS themes match palette sources"
[ -n "${GTKTHEME_QEMU:-}" ] || exit 0
WD=${GTKTHEME_WD:?GTKTHEME_WD needed with GTKTHEME_QEMU}
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
dark_raised=$(awk -F'\t' '$1 == "surface_raised" {print $2}' assets/palette/dark.tsv)
CSD_THEME=Osum-dark CSD_SHOTONLY=1 CSD_WAIT=200 bash tools/linuxapps/csdbar.sh "$WD" "$OUT" > "$OUT/run.log" 2>&1
python3 -I tools/gtktheme/titlebar_pixel.py "$OUT/idle.ppm" "$dark_raised"
