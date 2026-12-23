#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# B slices and reordering: every frame in display order against ffmpeg.
set -uo pipefail
cd "$(dirname "$0")/../.."

TMPD=$(mktemp -d)
. tools/lib/summary.sh; summary_begin BFRAMES
trap 'summary_guard; rm -rf "$TMPD"; summary_exit_status || exit 1' EXIT
trap 'exit 1' HUP INT TERM

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/vplay/hostgate.sh

hg_requirements || exit 0
hg_build || { summary_emit "$pass" "$fail" 0; exit 1; }
MED="$TMPD/med"
bash tools/bframes/mkmedia.sh "$MED" > "$TMPD/med.log" 2>&1 \
    || { bad "mkmedia.sh failed"; tail -5 "$TMPD/med.log"; summary_emit "$pass" "$fail" 0; exit 1; }

echo "== frames in display order =="
while read -r name w h n ext; do
    hg_frames "[$name] ${w}x${h}, $n frames" "$MED/$name.$ext"
done < "$MED/list.txt"
ffmpeg -v error -y -i "$MED/b_pyr.mp4" -c copy "$TMPD/b_pyr.mkv" && hg_frames "[b_pyr] in Matroska" "$TMPD/b_pyr.mkv"

echo "== counter-proof =="
# The reordered stream shown in file order must not match.
ffmpeg -v error -y -f h264 -framerate 10 -i "$MED/ro_min.src.h264" -c copy "$TMPD/plain.mp4"
hg_probe "$TMPD/plain.mp4" "$TMPD/plain.probe"
if python3 -I tools/vplay/refhash.py "$MED/ro_min.mp4" "$TMPD/plain.probe" >/dev/null 2>&1; then
    bad "COUNTER-PROOF: the comparison does not see a wrong frame order"
else
    ok "COUNTER-PROOF: a wrong frame order is seen"
fi

echo "== damaged files =="
hg_fuzz 40 "$MED/b_pyr.mp4" "$MED/b_noise.mp4" "$TMPD/b_pyr.mkv"

echo
summary_emit "$pass" "$fail" 14 || exit 1
[ "$fail" = 0 ] || exit 1
exit 0
