#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/drag/trail.sh -- r53: a dragged window leaves nothing beside it (four directions, wallpaper compared pixel by pixel).
# The lift is set to its maximum (12 %) so the held picture reaches far past the window, like a large window on a laptop.
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
bash tools/design/eh6.sh "$TMPD/out" accel=kvm tafel=nein themeextra="lift=120" \
    drehbuch="$(pwd)/tools/drag/trail.txt" > "$TMPD/drive.log" 2>&1
grep -a "^schleppfoto: geom\|FEHLGESCHLAGEN\|^FAILED" "$TMPD/drive.log"
python3 tools/drag/trail_check.py "$TMPD/out" "$TMPD/drive.log"; rc=$?
if [ -n "${KEEP:-}" ]; then mkdir -p "$KEEP"; cp "$TMPD"/out/*.ppm "$TMPD/out/serial.txt" "$TMPD/drive.log" "$KEEP/"; fi
[ $rc = 0 ] && echo "TRAIL: passed" || echo "TRAIL: FAILED (rc=$rc)"
exit $rc
