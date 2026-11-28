#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
: > "$TMPD/flag"
bash tools/design/eh6.sh "$TMPD/run" accel=kvm tafel=nein moreprogs=term "xfile=/etc/termdump=$TMPD/flag" drehbuch=tools/termr3/features.txt > "$TMPD/run.log" 2>&1
S="$TMPD/run/serial.txt"
[ -n "${FEATURES_KEEP:-}" ] && { mkdir -p "$FEATURES_KEEP"; cp "$S" "$TMPD/run.log" "$FEATURES_KEEP/"; }
python3 tools/termr3/features.py "$S"
rc=$?
if [ -n "${FEATURES_SHOTS:-}" ]; then
    mkdir -p docs/shots/termr3
    for n in "$TMPD"/run/f*.ppm; do python3 tools/design/ppm2png.py "$n" "docs/shots/termr3/$(basename "$n" .ppm).png" > /dev/null 2>&1; done
fi
exit $rc
