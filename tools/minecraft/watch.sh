#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Host side of the window probe: screenshot and synthetic input once the guest has drawn.  watch.sh <run-dir> <out-dir>
set -uo pipefail
RUN=${1:?run directory with ser.txt and mon.sock}
OUT=${2:?output directory}
WAIT_S=${MC_WAIT_S:-3000}
mon() { printf '%s\n' "$1" | socat -t10 - "UNIX-CONNECT:$RUN/mon.sock" > /dev/null 2>&1; }
for ((i = 0; i < WAIT_S; i++)); do
    grep -qaF "PROBE first frame" "$RUN/ser.txt" 2>/dev/null && break
    sleep 1
done
sleep 8
mon "screendump $OUT/window.ppm"
sleep 2
for key in a b; do mon "sendkey $key"; sleep 1; done
for step in 1 2 3 4; do mon "mouse_move 5 5"; sleep 1; done
mon "mouse_button 1"; sleep 1; mon "mouse_button 0"
sleep 2
mon "screendump $OUT/after-input.ppm"
