#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Boots the desktop in QEMU and runs the measuring program kernel/user/deskperf.fi in it: it must read the frame and
# CPU counters and report. The numbers of a QEMU guest say nothing about a device; there, run `deskperf` itself.
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
cat > "$D/script.txt" <<'SCRIPT'
warteauf 'launcher: ready' || 90
warteauf '^deskperf: seconds=' || 60
SCRIPT
bash tools/design/capture.sh "$D/run" uitrace=yes accel=kvm drehbuch="$D/script.txt" \
    "extra=wigapp=/bin/deskperf,seconds=5 wighalt=150" "progs=desktop taskbar settings launcher explorer edit sh echo ls cat theme deskperf" > "$D/capture.log" 2>&1
line=$(grep -a '^deskperf:' "$D/run/serial.txt" 2>/dev/null)
echo "$line"
if echo "$line" | grep -qE '^deskperf: seconds=5 kernel_frames=[0-9]+ compositor_frames=0 cpu_busy_percent=[0-9]+ cpu_us_all_per_frame=[0-9]+'; then
    echo "OK   deskperf reports on the desktop"
else
    echo "FAIL no report"
    tail -15 "$D/capture.log"
    exit 1
fi
