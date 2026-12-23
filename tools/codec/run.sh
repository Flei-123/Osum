#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# H.264 across sizes, motion, skip blocks and slices: every frame against ffmpeg, damaged streams.
set -uo pipefail
cd "$(dirname "$0")/../.."

TMPD=$(mktemp -d)
. tools/lib/summary.sh; summary_begin CODEC
trap 'summary_guard; rm -rf "$TMPD"; summary_exit_status || exit 1' EXIT
trap 'exit 1' HUP INT TERM

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/vplay/hostgate.sh

# Ratchet: decoders and demuxers live in the Firn library (lib/media), never as copies in the OS.
echo "== one decoder stack =="
copies=$(find kernel/user -name '*.fi' | grep -E '/(codec|media)(/|\.fi$)|/(h26[45]|mp[34]|vp[89]|av1|aac|flac|opus|vorbis|wav)[a-z0-9_]*\.fi$')
if [ -z "$copies" ]; then
    ok "no decoder copies under kernel/user"
else
    bad "decoder copies under kernel/user, use lib/media instead:"; printf '%s\n' "$copies" | sed 's/^/        /'
fi

hg_requirements || exit 0
hg_build || { summary_emit "$pass" "$fail" 0; exit 1; }
MED="$TMPD/med"
bash tools/codec/mkmedia.sh "$MED" > "$TMPD/med.log" 2>&1 \
    || { bad "mkmedia.sh failed"; tail -5 "$TMPD/med.log"; summary_emit "$pass" "$fail" 0; exit 1; }

echo "== frames =="
while read -r name w h n; do
    ffmpeg -nostdin -v error -y -f h264 -framerate 10 -i "$MED/$name.264" -c copy "$MED/$name.mp4" \
        && hg_frames "[$name] ${w}x${h}, $n frames" "$MED/$name.mp4"
done < "$MED/liste.txt"

echo "== damaged files =="
hg_fuzz 40 "$MED/p_bewegt.mp4" "$MED/slices.mp4" "$MED/i_sd.mp4"

echo "== surface rule =="
if bash tools/check-ui.sh > "$TMPD/ui.txt" 2>&1; then
    ok "check-ui: $(tail -1 "$TMPD/ui.txt")"
else
    bad "check-ui fails"; tail -10 "$TMPD/ui.txt" | sed 's/^/        /'
fi

echo
summary_emit "$pass" "$fail" 16 || exit 1
[ "$fail" = 0 ] || exit 1
exit 0
