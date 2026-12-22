#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/smoke/run.sh -- the mandatory quick boot: real desktop, Settings and Terminal opened through the start menu,
# no panic. Deliberately one boot and few programs; the broad desktop, launcher and PS/2 checks run before a merge.
#
#   /root/jarvis/bin/heavy bash tools/smoke/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
PROGS="desktop taskbar settings launcher explorer term sh"

python3 -I tools/smoke/judge.py --selftest || { echo "SMOKE: the judge cannot be trusted"; exit 1; }
bash tools/design/eh6.sh "$TMPD/run" accel=kvm res=1280x800 "progs=$PROGS" drehbuch=tools/smoke/apps.txt \
    > "$TMPD/run.log" 2>&1
[ -s "$TMPD/run/serial.txt" ] || { echo "  FAIL  no serial output"; tail -20 "$TMPD/run.log"; exit 1; }
if python3 -I tools/smoke/judge.py "$TMPD/run/serial.txt"; then
    echo "SMOKE: passed"
else
    tail -20 "$TMPD/run.log"
    echo "SMOKE: failed"
    exit 1
fi
