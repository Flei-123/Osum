#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-only
# On an OrientOS device: device.sh <clip> <seconds> plays the clip in the viewer and prints shown and dropped
# frames, the largest clock step between shown frames, the window frame gaps and the process list.
LOG=/tmp/smoothvideo.log
/bin/viewer -t -q "$1" > "$LOG" 2>&1 &
PID=$!
/bin/busybox sleep "$2"
/bin/ps
/bin/busybox grep gap_ /proc/frames
kill $PID
/bin/busybox awk '
    /^vplay: show/ { for (i = 1; i <= NF; i++) if ($i ~ /^clock=/) now = substr($i, 7) + 0
                     if (shown++ && now - last > gap) gap = now - last; last = now }
    /^vplay: drop/ { dropped++ }
    END { print "shown=" shown + 0, "dropped=" dropped + 0, "max_gap_ms=" gap + 0 }' "$LOG"
