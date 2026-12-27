#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat theme"
script() {
  echo "warte 12"
  echo "klick 45,749"; echo "warte 3"
  echo "klickauf start_Settings"; echo "warte 12"
  echo "klicksuche srecttabv 700,400"; echo "warte 12"
  # The pointer rests on the switch before the first picture: the knob's hover growth is then in every picture.
  echo "fahreauf srectwhq"; echo "warte 2"
  echo "foto 00-before"
  # A series starts with the click itself; `klickauf` returns 1.2 s later, when most of the way is done.
  echo "serie click 12 frame 150"
  echo "warte 30"
  echo "foto 09-after"
}
SLOWEST_MOTION=3000  # MOTION_USER_MAX in thengine.fi; the theme ignores anything above it and runs at normal speed
for mode in slow off; do
  D="$OUT/$mode"
  mkdir -p "$D"
  script > "$D-drehbuch.txt"
  if [ "$mode" = slow ]; then extra="motion=$SLOWEST_MOTION"; else extra="motion=0"; fi
  bash tools/design/eh6.sh "$D" res=1280x800 accel=kvm mode=light moreprogs=term progs="$PROGS" tafel=nein themeextra="$extra" drehbuch="$D-drehbuch.txt" > "$D.log" 2>&1
  rm -f "$D-drehbuch.txt"
done
rm -rf "$OUT/build"
python3 -I tools/toggle/check.py "$OUT/slow" "$OUT/off" | tee "$OUT/result.txt"
! grep -q '^  FAIL' "$OUT/result.txt"
