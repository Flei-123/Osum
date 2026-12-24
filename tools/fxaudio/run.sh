#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fxaudio/run.sh <workdir from prep-firefox.sh> -- real Firefox plays a WebAudio sine (data: page) through libpulse and /bin/pulsed into the kernel mixer and the QEMU HDA capture. heavy bash tools/fxaudio/run.sh <wd>
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir}
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
pass=0; fail=0
ck() { if [ "$2" = ok ]; then pass=$((pass+1)); echo "  ok   $1"; else fail=$((fail+1)); echo "  FAIL $1"; fi; }
. tools/pulse/build.sh
build_pulsed "$D/pulsed" "$D/build.log" && ck "pulsed builds" ok || { ck "pulsed builds" no; grep -v '^warning' "$D/build.log" | head -10; exit 1; }
[ -e "$WD/fx-root/usr/lib/libpulse.so.0" ] || { echo "  FAIL the workdir has no libpulse: rebuild it with tools/linuxapps/prep-firefox.sh $WD"; exit 1; }
musl-gcc -O1 -Wall -o "$D/mixwatch" tools/fxaudio/mixwatch.c && ck "mixwatch builds" ok || { ck "mixwatch builds" no; exit 1; }
if [ -z "${KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$D/k0.img" --stufe 0 > "$D/kernel.log" 2>&1 && ck "kernel builds" ok || { ck "kernel builds" no; tail -5 "$D/kernel.log"; exit 1; }
    export KERNEL="$D/k0.img"
fi
export KARGS="osum vfs nokbd nosched noproc nofs fremdtrace audio nosounds"
guest_run() {
    local name=$1 server=$2
    sed "s/@WATCH_S@/${FXA_WATCH_S:-150}/;s#@PULSED@#$server#g" "${FXA_GUEST:-tools/fxaudio/guest.sh}" > "$D/guest.sh"
    grep -v '^/etc/inittab' "$WD/fxrun/spec.txt" > "$D/$name.spec"
    printf '/alsa/@755\n/alsa/mixwatch=%s@755\n/bin/pulsed=%s@755\n' "$D/mixwatch" "$D/pulsed" >> "$D/$name.spec"
    QEMU_EXTRA="-audiodev wav,id=snd0,path=$D/$name.wav,out.frequency=48000,out.channels=2,out.format=s16 -device intel-hda -device hda-duplex,audiodev=snd0" \
        SPEC="$D/$name.spec" BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-900} bash tools/linuxapps/run.sh "$WD" "$D/guest.sh" "$D/$name" > "$D/$name.log" 2>&1
}
guest_run pulse /bin/pulsed
S="$D/pulse/ser.clean"
[ -n "${KEEP_SERIAL:-}" ] && cp "$S" "$KEEP_SERIAL"
grep -a '^MIX\|^FXA' "$S" | tail -${TAIL:-14}
grep -aq '^MIX DONE streams=[1-9]' "$S" && ck "kernel mixer shows a stream opened by Firefox" ok || ck "kernel mixer shows a stream opened by Firefox" no
grep -a '^MIX t=' "$S" | grep -aq 'cmd=.*firefox' && ck "stream pid belongs to a firefox process" ok || ck "stream pid belongs to a firefox process" no
grep -a '^MIX t=' "$S" | tail -1 | grep -aqE 'peakmax=[1-9][0-9]*' && ck "stream peak above zero" ok || ck "stream peak above zero" no
grep -a '^MIX t=' "$S" | tail -1 | grep -aqE 'frames=[0-9]{5,}' && ck "at least 10000 frames written" ok || ck "at least 10000 frames written" no
grep -aq '^MIX DONE .* enough=1' "$S" && ck "8 s of audio flowed" ok || ck "8 s of audio flowed" no
python3 -I tools/fxaudio/wavtone.py "$D/pulse.wav" > "$D/wav.chk" 2>&1
r=$(grep -oE 'rms=[0-9]+' "$D/wav.chk" | grep -oE '[0-9]+$'); t=$(grep -oE 'tone=[0-9]+' "$D/wav.chk" | grep -oE '[0-9]+$')
cat "$D/wav.chk"
[ -n "$r" ] && [ "$r" -gt 1000 ] && ck "HDA capture holds sound (rms=$r)" ok || ck "HDA capture holds sound (rms=${r:-none})" no
[ -n "$t" ] && [ -n "$r" ] && [ "$t" -gt $((r * 6 / 10)) ] && ck "capture is the 440 Hz tone (tone=$t of rms=$r)" ok || ck "capture is the 440 Hz tone (tone=${t:-none})" no
if [ -z "${FXA_NO_COUNTER:-}" ]; then
guest_run silent ""
S2="$D/silent/ser.clean"
grep -a '^MIX DONE' "$S2"
grep -aq '^MIX DONE streams=0' "$S2" && ck "counter-proof: without pulsed Firefox opens no kernel stream" ok || ck "counter-proof: without pulsed Firefox opens no kernel stream" no
python3 -I tools/fxaudio/wavtone.py "$D/silent.wav" > "$D/wav2.chk" 2>&1
r2=$(grep -oE 'rms=[0-9]+' "$D/wav2.chk" | grep -oE '[0-9]+$')
[ -n "$r2" ] && [ "$r2" -lt 50 ] && ck "counter-proof: without pulsed the capture is silent (rms=$r2)" ok || ck "counter-proof: without pulsed the capture is silent (rms=${r2:-none})" no
fi
echo "FXAUDIO: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
