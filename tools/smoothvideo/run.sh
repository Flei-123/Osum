#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Smooth playback: a paced run of the player's media core on the host (dropped frames, largest gap between
# frames) and the two things in the tree that keep it smooth.
set -uo pipefail
cd "$(dirname "$0")/../.."
. "$(dirname "$0")/../lib/summary.sh"
summary_begin SMOOTHVIDEO
D=$(mktemp -d); trap 'summary_guard; rm -rf "$D"' EXIT
. tools/lib/firnenv.sh
command -v ffmpeg >/dev/null || { summary_note "skipped, ffmpeg is missing"; exit 0; }

FPS=24
SECONDS_LONG=3
MAX_GAP_MS=125   # three frames
STALL_MS=80      # two frames of extra work per shown frame
pass=0; fail=0
ok() { echo "  OK    $1"; pass=$((pass + 1)); }
bad() { echo "  FAIL  $1"; fail=$((fail + 1)); }
val() { grep -a -m1 "^$1 " "$D/out" | cut -d' ' -f2; }
play() { STALL_MS=$1 timeout 60 "$D/playsim" < "$D/clip.mp4" > "$D/out" 2>&1; }

ffmpeg -nostdin -y -v error -f lavfi -i "testsrc2=size=640x360:rate=$FPS" -t $SECONDS_LONG -c:v libx264 \
    -pix_fmt yuv420p "$D/clip.mp4" || { bad "clip"; summary_emit "$pass" "$fail" 0; exit 1; }
# shellcheck disable=SC2046
if bash tools/vplay/build_hostprobe.sh "$D" "$PWD/tools/smoothvideo/playsim.fi" $(prog_opt viewer) > "$D/build.log" 2>&1; then
    play 0
    if [ "$(val dropped)" = 0 ] && [ "$(val shown)" = $((FPS * SECONDS_LONG)) ] && [ "$(val max_gap_ms)" -le $MAX_GAP_MS ]; then
        ok "360p$FPS: shown $(val shown), dropped 0, largest gap $(val max_gap_ms) ms"
    else
        bad "360p$FPS: shown $(val shown), dropped $(val dropped), largest gap $(val max_gap_ms) ms"
    fi
    play $STALL_MS
    if [ "$(val dropped)" -gt 0 ] 2>/dev/null; then ok "counter-proof: a slow player drops $(val dropped) frames"
    else bad "counter-proof: a slow player drops nothing"; fi
else
    bad "playsim does not build"; head -8 "$D/build.log"
fi

if [ -n "$(prog_opt viewer)" ] && grep -q 'prog_opt "$p"' tools/usbimg/build.sh && grep -q 'prog_opt "$program"' tools/lib/userprog.sh; then
    ok "image and test beds build the viewer optimised"
else
    bad "a build of the viewer ignores prog_opt"
fi
# One sleeper: the window loop. A second sleep in the player adds to it and shows frames late.
if [ "$(grep -c 'sleep_ms(' kernel/user/vplay/vpplay.fi)" = 1 ] && grep -q 'fuiapp.wake_within(' kernel/user/vplay/vpplay.fi; then
    ok "the player sleeps through the window loop only (plus the -w stall switch)"
else
    bad "the player sleeps on its own again"
fi

summary_emit "$pass" "$fail" 0
[ "$fail" -eq 0 ]
