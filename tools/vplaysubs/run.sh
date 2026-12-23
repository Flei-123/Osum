#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Subtitles, sound tracks and the seek preview: damaged subtitle files on the host, then booted walks
# (controls at 100 % light; look in the dark scheme at 100 % and the light one at 200 %).
# Start through /root/jarvis/bin/heavy. KEEP=<dir> keeps serial lines and screenshots.
set -uo pipefail
cd "$(dirname "$0")/../.."
. "$(dirname "$0")/../lib/summary.sh"
summary_begin VPLAYSUBS
D=$(mktemp -d); trap 'summary_guard; rm -rf "$D"' EXIT
. tools/lib/firnenv.sh
command -v ffmpeg >/dev/null || { summary_note "skipped, ffmpeg is missing"; exit 0; }

# A film with two sound tracks and an embedded subtitle, a readable file next to it and a broken one.
mkdir "$D/media"
printf '1\n00:00:00,500 --> 00:01:25,000\nEmbedded one\n' > "$D/embedded.srt"
printf '1\n00:00:00,500 --> 00:01:25,000\nExternal one\n<i>second line</i>\n' > "$D/media/zz.en.srt"
python3 -I -c 'import random,sys; random.seed(1); sys.stdout.buffer.write(b"00:00:01 --> " + random.randbytes(4096))' > "$D/media/zz.srt"
ffmpeg -nostdin -y -v error -f lavfi -i "testsrc2=size=320x180:rate=10" -f lavfi -i "sine=frequency=440:sample_rate=44100" \
    -f lavfi -i "sine=frequency=880:sample_rate=44100" -i "$D/embedded.srt" -map 0:v -map 1:a -map 2:a -map 3:s \
    -c:v libx264 -profile:v baseline -pix_fmt yuv420p -g 10 -qp 30 -c:a aac -b:a 64k -c:s srt \
    -metadata:s:a:0 language=ger -metadata:s:a:1 language=eng -metadata:s:s:0 language=ger -t 90 "$D/media/zz.mkv" \
    || { echo "  FAIL  clip"; summary_emit 0 1 0; exit 1; }

{
    if grep -nE '"([^"\\]|\\[^0])*"\.p as u64' kernel/user/vplay/*.fi > "$D/open.log"; then
        echo "  FAIL  a text without a terminator reaches the player's text helpers"; head -5 "$D/open.log"
    else
        echo "  OK    every literal handed to a text helper is terminated"
    fi
    if "$FIRNC" --profile=app tools/vplaysubs/subprobe.fi -o "$D/subprobe" > "$D/probe.log" 2>&1; then
        echo "  OK    the subtitle reader builds for the host"
        if python3 -I tools/vplay/fuzz.py "$D/subprobe" "$D/fuzz" 400 "$D/embedded.srt" "$D/media/zz.en.srt" "$D/media/zz.srt" > "$D/fuzz.log" 2>&1; then
            echo "  OK    damaged subtitle files: $(tail -1 "$D/fuzz.log")"
        else
            echo "  FAIL  damaged subtitle files: $(tail -1 "$D/fuzz.log")"
        fi
    else
        echo "  FAIL  subprobe does not build"; head -8 "$D/probe.log"
    fi
} | tee "$D/host.res"

bash tools/vplayui/shot.sh "$D/walk" "$D/media" "$PWD/tools/vplaysubs/walk.txt" &
p1=$!
bash tools/vplayui/shot.sh "$D/dark" "$D/media" "$PWD/tools/vplaysubs/look.txt" dark 1 &
p2=$!
bash tools/vplayui/shot.sh "$D/light200" "$D/media" "$PWD/tools/vplaysubs/look.txt" light 2 &
p3=$!
wait $p1 $p2 $p3

python3 -I tools/vplaysubs/check.py "$D/walk" walk | tee "$D/walk.res"
python3 -I tools/vplaysubs/check.py "$D/dark" "dark 100%" | tee "$D/dark.res"
python3 -I tools/vplaysubs/check.py "$D/light200" "light 200%" | tee "$D/light.res"
[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp -r "$D/walk" "$D/dark" "$D/light200" "$KEEP/"; }
pass=$(cat "$D"/*.res | grep -ac '^  OK')
fail=$(cat "$D"/*.res | grep -ac '^  FAIL')
summary_emit "$pass" "$fail" 20
