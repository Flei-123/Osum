#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fxvideo/run.sh <workdir from prep-firefox.sh> -- real Firefox plays an H.264 MP4 (High profile, decoded by the system libavcodec
# the Linux way) in the Osum guest under QEMU; frames are counted by the page (getVideoPlaybackQuality). heavy bash tools/fxvideo/run.sh <wd>
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir}
FRAMES=100
MIN_FPS=${FXV_MIN_FPS:-4}
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
pass=0; fail=0
ck() { if [ "$2" = ok ]; then pass=$((pass+1)); echo "  ok   $1"; else fail=$((fail+1)); echo "  FAIL $1"; fi; }
SPEC_IN="$WD/fxrun/spec.txt"
grep -q '^/usr/lib/libavcodec.so.62' "$SPEC_IN" && ck "bundle carries libavcodec (prep-firefox.sh --libs-of)" ok || { ck "bundle carries libavcodec (prep-firefox.sh --libs-of)" no; exit 1; }
ffmpeg -y -v error -f lavfi -i "testsrc2=size=320x240:rate=25" -frames:v $FRAMES -c:v libx264 -profile:v high -pix_fmt yuv420p \
    -movflags +faststart "$D/v.mp4" && ck "test MP4 built (H.264 High, $FRAMES frames)" ok || { ck "test MP4 built" no; exit 1; }
if [ -z "${KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$D/k0.img" --stufe 0 > "$D/kernel.log" 2>&1 && ck "kernel builds" ok || { ck "kernel builds" no; tail -5 "$D/kernel.log"; exit 1; }
    export KERNEL="$D/k0.img"
fi
export KARGS="osum vfs nokbd nosched noproc nofs fremdtrace nosounds"
guest_run() { # name spec-filter-regex (lines matching it are dropped from the bundle)
    local name=$1 drop=$2
    sed "s/@WATCH_S@/${FXV_WATCH_S:-240}/" tools/fxvideo/guest.sh > "$D/guest.sh"
    grep -v -E "^/etc/inittab|$drop" "$SPEC_IN" > "$D/$name.spec"
    printf '/tmp/v.mp4=%s@644\n' "$D/v.mp4" >> "$D/$name.spec"
    SPEC="$D/$name.spec" BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-900} MEM=${MEM:-3072} \
        bash tools/linuxapps/run.sh "$WD" "$D/guest.sh" "$D/$name" > "$D/$name.log" 2>&1
}
guest_run with 'NOMATCH-KEEP-ALL'
S="$D/with/ser.clean"
[ -n "${KEEP_SERIAL:-}" ] && cp "$S" "$KEEP_SERIAL"
grep -aq FX-END "$S" || { echo "  guest did not reach FX-END; runner log:"; tail -8 "$D/with.log"; tail -3 "$D/with/qemu.txt"; }
grep -a '^FXV\|FFmpegRuntimeLinker' "$S" | tail -${TAIL:-16}
grep -aq "^FXV meta 320x240" "$S" && ck "Firefox reads the MP4 (metadata 320x240)" ok || ck "Firefox reads the MP4 (metadata 320x240)" no
grep -aq "^FXV error" "$S" && ck "no media error" no || ck "no media error" ok
end=$(grep -a "^FXV ended" "$S" | tail -1)
frames=$(echo "$end" | grep -oE 'frames=[0-9]+' | grep -oE '[0-9]+$'); ms=$(echo "$end" | grep -oE 'ms=[0-9]+' | grep -oE '[0-9]+$')
[ -n "$frames" ] && [ "$frames" -ge $((FRAMES - 2)) ] && ck "decoded frames counted by the page: $frames of $FRAMES" ok || ck "decoded frames counted by the page: ${frames:-none} of $FRAMES" no
if [ -n "$frames" ] && [ -n "$ms" ] && [ "$ms" -gt 0 ]; then
    fps=$((frames * 1000 / ms)); echo "  info playback $frames frames in $ms ms = $fps fps (source 25 fps)"
    [ "$fps" -ge "$MIN_FPS" ] && ck "playback speed $fps fps >= $MIN_FPS" ok || ck "playback speed $fps fps >= $MIN_FPS" no
else ck "playback speed measured" no; fi
if [ -z "${FXV_NO_COUNTER:-}" ]; then
    guest_run without '^/usr/lib/libavcodec'
    S2="$D/without/ser.clean"
    grep -a '^FXV' "$S2" | tail -4
    grep -aq "^FXV error" "$S2" && ck "counter-proof: bundle without libavcodec cannot play the MP4" ok || ck "counter-proof: bundle without libavcodec cannot play the MP4" no
fi
echo "FXVIDEO: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
