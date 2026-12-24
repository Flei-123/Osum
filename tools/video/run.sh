#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# MP4/MOV playback core: every decoded frame and the lossless sound against ffmpeg, damaged files.
set -uo pipefail
cd "$(dirname "$0")/../.."

TMPD=$(mktemp -d)
. tools/lib/summary.sh; summary_begin VIDEO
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
bash tools/video/mkmedia.sh "$MED" > "$TMPD/med.log" 2>&1 \
    || { bad "mkmedia.sh failed"; tail -5 "$TMPD/med.log"; summary_emit "$pass" "$fail" 0; exit 1; }

echo "== frames =="
while read -r name w h n ext; do
    hg_frames "[$name] ${w}x${h}, $n frames" "$MED/$name.$ext"
done < "$MED/list.txt"
hg_frames "[high] High profile" "$MED/x_high.mp4"
hg_frames "[big] 1920x1080" "$MED/x_big.mp4"

echo "== sound =="
hg_pcm "[av] PCM in MOV" "$MED/av.mov"
hg_pcm "[audio_only] PCM in MOV without picture" "$MED/audio_only.mov"

echo "== counter-proof =="
python3 -I - "$MED/p_moov_end.mp4" "$TMPD/shifted.mp4" <<'PY'
import struct, sys
data = bytearray(open(sys.argv[1], "rb").read())
at = data.index(b"stco") + 12
data[at:at + 4] = struct.pack(">I", struct.unpack(">I", data[at:at + 4])[0] + 7)
open(sys.argv[2], "wb").write(data)
PY
hg_probe "$TMPD/shifted.mp4" "$TMPD/shifted.probe"
if python3 -I tools/vplay/refhash.py "$MED/p_moov_end.mp4" "$TMPD/shifted.probe" >/dev/null 2>&1; then
    bad "COUNTER-PROOF: a shifted chunk offset is not noticed"
else
    ok "COUNTER-PROOF: a shifted chunk offset breaks frames"
fi

echo "== damaged files =="
hg_fuzz 40 "$MED/p_long.mp4" "$MED/p_faststart.mp4" "$MED/av.mov"

echo
summary_emit "$pass" "$fail" 16 || exit 1
[ "$fail" = 0 ] || exit 1
exit 0
