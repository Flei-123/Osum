#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/ghost/run.sh -- drag ghost in the compositor (kernel/ui/wm/wmghost.fi). Start through /root/jarvis/bin/heavy.
# Boots the stick's machine, drives real mouse events and compares screenshots at the same end point: control drag
# without payload, file drag held (ghost must show), after Esc and after release (ghost must be gone).
# Counter-proof: the judge with the control picture standing in for the held one must fail. GHOST_KEEP=<dir> keeps the pictures.
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
bash tools/design/eh6.sh "$TMPD/run" accel=kvm ${GHOST_EXTRA:-} drehbuch=tools/ghost/ghost.txt > "$TMPD/run.log" 2>&1
if [ -n "${GHOST_KEEP:-}" ]; then
    mkdir -p "$GHOST_KEEP"; cp "$TMPD/run.log" "$GHOST_KEEP/"
    for n in "$TMPD"/run/*.ppm; do [ -s "$n" ] && python3 tools/design/ppm2png.py "$n" "$GHOST_KEEP/$(basename "$n" .ppm).png" > /dev/null 2>&1; done
fi
tail -2 "$TMPD/run.log"
python3 -I tools/ghost/check.py "$TMPD/run"; rc=$?
python3 -I tools/ghost/check.py "$TMPD/run" counter > "$TMPD/counter.txt"; crc=$?
grep -a "ghost visible" "$TMPD/counter.txt"
[ "$crc" = 0 ] && { echo "  FAIL  counter-proof did not fail"; rc=1; }
echo "GHOST-GATE: exit $rc"; exit $rc
