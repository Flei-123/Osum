#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Player controls in booted guests: file dialog, keys, fullscreen with hiding controls, mini window, resume,
# media key, drag and drop, plus the layout in the dark scheme at 100 % and in the light one at 200 %.
# 150 % is not covered: the single-screen uiscale knob only takes whole numbers.
# Start through /root/jarvis/bin/heavy. KEEP=<dir> keeps serial lines and screenshots.
set -uo pipefail
cd "$(dirname "$0")/../.."
. "$(dirname "$0")/../lib/summary.sh"
summary_begin VPLAYUI
trap summary_guard EXIT
D=$(mktemp -d); trap 'summary_guard; rm -rf "$D"' EXIT
command -v ffmpeg >/dev/null || { summary_note "skipped, ffmpeg is missing"; exit 0; }

ffmpeg -y -v error -f lavfi -i "testsrc2=size=176x144:rate=10" -f lavfi -i "sine=frequency=440:sample_rate=44100" \
    -c:v libx264 -profile:v baseline -pix_fmt yuv420p -g 10 -qp 30 -c:a aac -b:a 64k -ar 44100 -ac 2 -t 90 "$D/clip.mp4" \
    || { echo "  FAIL  clip"; summary_emit 0 1 0; exit 1; }

bash tools/vplayui/shot.sh "$D/walk" "$D/clip.mp4" "$PWD/tools/vplayui/walk.txt" &
p1=$!
bash tools/vplayui/shot.sh "$D/dark" "$D/clip.mp4" "$PWD/tools/vplayui/look.txt" dark 1 &
p2=$!
bash tools/vplayui/shot.sh "$D/light200" "$D/clip.mp4" "$PWD/tools/vplayui/look.txt" light 2 &
p3=$!
wait $p1 $p2 $p3

python3 -I tools/vplayui/check.py "$D/walk" | tee "$D/walk.res"
python3 -I tools/vplayui/check_look.py "$D/dark" "dark 100%" | tee "$D/dark.res"
python3 -I tools/vplayui/check_look.py "$D/light200" "light 200%" | tee "$D/light.res"
[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp -r "$D/walk" "$D/dark" "$D/light200" "$KEEP/"; }
pass=$(cat "$D"/*.res | grep -ac '^  OK')
fail=$(cat "$D"/*.res | grep -ac '^  FAIL')
summary_emit "$pass" "$fail" 25
