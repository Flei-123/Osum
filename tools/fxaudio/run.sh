#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fxaudio/run.sh <workdir from prep-firefox.sh> -- real Firefox plays a WebAudio sine (data: page) through the libasound shim into the kernel mixer and the QEMU HDA capture. heavy bash tools/fxaudio/run.sh <wd>
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir}
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
pass=0; fail=0
ck() { if [ "$2" = ok ]; then pass=$((pass+1)); echo "  ok   $1"; else fail=$((fail+1)); echo "  FAIL $1"; fi; }
$FIRNC --shared -o "$D/libasound.so.2" lib/alsa/libasound.fi > "$D/build.log" 2>&1 && ck "shim builds" ok || { ck "shim builds" no; head -10 "$D/build.log"; exit 1; }
nm -D --undefined-only "$WD/fx-root/usr/lib/firefox/libxul.so" | awk '{print $2}' | grep -E '^snd_' | sort > "$D/need.txt"
nm -D --defined-only "$D/libasound.so.2" | awk '{print $3}' | sort > "$D/have.txt"
missing=$(comm -23 "$D/need.txt" "$D/have.txt" | tr '\n' ' ')
[ -z "$missing" ] && ck "shim exports every snd_* symbol libxul imports ($(wc -l < "$D/need.txt"))" ok || ck "shim misses libxul symbols: $missing" no
musl-gcc -O1 -Wall -o "$D/mixwatch" tools/fxaudio/mixwatch.c && ck "mixwatch builds" ok || { ck "mixwatch builds" no; exit 1; }
if [ -z "${KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$D/k0.img" --stufe 0 > "$D/kernel.log" 2>&1 && ck "kernel builds" ok || { ck "kernel builds" no; tail -5 "$D/kernel.log"; exit 1; }
    export KERNEL="$D/k0.img"
fi
export KARGS="osum vfs nokbd nosched noproc nofs fremdtrace audio nosounds"
SHIM_BUNDLE_DIR=/usr/share/xfx/lib
ALPINE_ASOUND=${FXA_ALPINE_ASOUND:-/root/fxhp/fx-root/usr/lib/libasound.so.2.0.0}
guest_run() {
    local name=$1 shim=$2
    sed "s/@WATCH_S@/${FXA_WATCH_S:-150}/;s#@SHIM_DIR@#$SHIM_BUNDLE_DIR#" "${FXA_GUEST:-tools/fxaudio/guest.sh}" > "$D/guest.sh"
    grep -v -E '^/etc/inittab|^/usr/lib/libasound.so.2.0.0=' "$WD/fxrun/spec.txt" > "$D/$name.spec"
    printf '/usr/lib/libasound.so.2.0.0=%s@755\n/alsa/@755\n/alsa/mixwatch=%s@755\n' "$ALPINE_ASOUND" "$D/mixwatch" >> "$D/$name.spec"
    [ -n "$shim" ] && printf '/usr/share/xfx/@755\n%s/@755\n%s/libasound.so.2=%s@755\n' "$SHIM_BUNDLE_DIR" "$SHIM_BUNDLE_DIR" "$shim" >> "$D/$name.spec"
    QEMU_EXTRA="-audiodev wav,id=snd0,path=$D/$name.wav,out.frequency=48000,out.channels=2,out.format=s16 -device intel-hda -device hda-duplex,audiodev=snd0" \
        SPEC="$D/$name.spec" BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-900} bash tools/linuxapps/run.sh "$WD" "$D/guest.sh" "$D/$name" > "$D/$name.log" 2>&1
}
guest_run shim "$D/libasound.so.2"
S="$D/shim/ser.clean"
[ -n "${KEEP_SERIAL:-}" ] && cp "$S" "$KEEP_SERIAL"
grep -a '^MIX\|^FXA' "$S" | tail -${TAIL:-14}
grep -aq '^MIX DONE streams=[1-9]' "$S" && ck "kernel mixer shows a stream opened by Firefox" ok || ck "kernel mixer shows a stream opened by Firefox" no
grep -a '^MIX t=' "$S" | grep -aq 'cmd=.*firefox' && ck "stream pid belongs to a firefox process" ok || ck "stream pid belongs to a firefox process" no
grep -a '^MIX t=' "$S" | tail -1 | grep -aqE 'peakmax=[1-9][0-9]*' && ck "stream peak above zero" ok || ck "stream peak above zero" no
grep -a '^MIX t=' "$S" | tail -1 | grep -aqE 'frames=[0-9]{5,}' && ck "at least 10000 frames written" ok || ck "at least 10000 frames written" no
grep -aq '^MIX DONE .* enough=1' "$S" && ck "8 s of audio flowed" ok || ck "8 s of audio flowed" no
python3 -I tools/fxaudio/wavtone.py "$D/shim.wav" > "$D/wav.chk" 2>&1
r=$(grep -oE 'rms=[0-9]+' "$D/wav.chk" | grep -oE '[0-9]+$'); t=$(grep -oE 'tone=[0-9]+' "$D/wav.chk" | grep -oE '[0-9]+$')
cat "$D/wav.chk"
[ -n "$r" ] && [ "$r" -gt 1000 ] && ck "HDA capture holds sound (rms=$r)" ok || ck "HDA capture holds sound (rms=${r:-none})" no
[ -n "$t" ] && [ -n "$r" ] && [ "$t" -gt $((r * 6 / 10)) ] && ck "capture is the 440 Hz tone (tone=$t of rms=$r)" ok || ck "capture is the 440 Hz tone (tone=${t:-none})" no
if [ -z "${FXA_NO_COUNTER:-}" ]; then
guest_run alpine ""
S2="$D/alpine/ser.clean"
grep -a '^MIX DONE' "$S2"
grep -aq '^MIX DONE streams=0' "$S2" && ck "counter-proof: bundle without the shim opens no kernel stream" ok || ck "counter-proof: bundle without the shim opens no kernel stream" no
python3 -I tools/fxaudio/wavtone.py "$D/alpine.wav" > "$D/wav2.chk" 2>&1
r2=$(grep -oE 'rms=[0-9]+' "$D/wav2.chk" | grep -oE '[0-9]+$')
[ -n "$r2" ] && [ "$r2" -lt 50 ] && ck "counter-proof: bundle without the shim leaves the capture silent (rms=$r2)" ok || ck "counter-proof: bundle without the shim leaves the capture silent (rms=${r2:-none})" no
fi
echo "FXAUDIO: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
