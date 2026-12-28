#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fxaudio/run.sh <workdir from prep-firefox.sh> -- real Firefox, started like on a device (xfx start, wayd, uid 1000), plays
# Opus/WebM and AAC/MP4 through MediaSource; libpulse, /bin/pulsed, kernel mixer, QEMU HDA capture. heavy bash tools/fxaudio/run.sh <wd>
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
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$D/setsess" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/setsess.c && ck "setsess builds" ok || { ck "setsess builds" no; exit 1; }
if [ -z "${KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$D/k0.img" --stufe 0 > "$D/kernel.log" 2>&1 && ck "kernel builds" ok || { ck "kernel builds" no; tail -5 "$D/kernel.log"; exit 1; }
    export KERNEL="$D/k0.img"
fi

tone() { ffmpeg -nostdin -loglevel error -f lavfi -i "sine=frequency=440:duration=12:sample_rate=48000" -af volume=4 -ac 2 "$@"; }
tone -c:a libopus "$D/tone.webm" && tone -c:a aac -movflags +frag_keyframe+empty_moov+default_base_moof "$D/tone.mp4" \
    && python3 -I tools/fxaudio/mkpage.py "$D/tone.webm" "$D/tone.mp4" "$D/fxa.html" && ck "media page built" ok || { ck "media page built" no; exit 1; }
cat assets/xfx/user.js > "$D/user.js"
for pref in '"browser.dom.window.dump.enabled", true' '"media.autoplay.default", 0' '"media.autoplay.blocking_policy", 0'; do
    echo "user_pref($pref);" >> "$D/user.js"
done
echo "file:///alsa/fxa.html" > "$D/xfx.url"
echo "MOZ_LOG=cubeb:3" > "$D/xfx.env"
printf '%064d\n' 0 > "$D/installed"   # any 64 digits: xfx only asks whether a pack was unpacked
printf 'root:x:0:0:root:/root:/bin/sh\ntester:x:1000:1000:Tester:/home/tester:/bin/sh\n' > "$D/passwd"
printf 'root:x:0:\naudio:x:18:\ntester:x:1000:\n' > "$D/group"

export KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace audio nosounds script=sh /etc/fx.sh;exit"
guest_run() {
    local name=$1 server=$2
    sed "s/@WATCH_S@/${FXA_WATCH_S:-200}/;s/@SETTLE_S@/${FXA_SETTLE_S:-30}/;s#@PULSED@#$server#g" tools/fxaudio/guest.sh > "$D/guest.sh"
    grep -v -E '^/etc/(inittab|passwd|group)=' "$WD/fxrun/spec.txt" > "$D/$name.spec"
    for dir in /etc/ /alsa/ /bin/ /home/ /run/ /tmp/ /var/ /var/log/ /usr/ /usr/share/ /usr/share/xfx/; do
        grep -q "^$dir@" "$D/$name.spec" || echo "$dir@755" >> "$D/$name.spec"
    done
    { echo "/home/tester/@700:1000:1000"
      printf '%s\n' "/alsa/mixwatch=$D/mixwatch@755" "/alsa/fxa.html=$D/fxa.html@644" "/bin/pulsed=$D/pulsed@755" "/bin/setsess=$D/setsess@755" \
          "/etc/passwd=$D/passwd@644" "/etc/group=$D/group@644" "/etc/xfx.url=$D/xfx.url@644" "/etc/xfx.env=$D/xfx.env@644" \
          "/usr/share/xfx/installed=$D/installed@644" "/usr/share/xfx/user.js=$D/user.js@644"; } >> "$D/$name.spec"
    QEMU_EXTRA="-audiodev wav,id=snd0,path=$D/$name.wav,out.frequency=48000,out.channels=2,out.format=s16 -device intel-hda -device hda-duplex,audiodev=snd0" \
        SPEC="$D/$name.spec" GUI=1 GUI_EXTRA=xfx BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-900} bash tools/linuxapps/run.sh "$WD" "$D/guest.sh" "$D/$name" > "$D/$name.log" 2>&1
}
guest_run pulse "pulsed \&"
S="$D/pulse/ser.clean"
[ -n "${KEEP_SERIAL:-}" ] && cp "$S" "$KEEP_SERIAL"
grep -a '^MIX\|FXA\|^xfx:\|Scudo' "$S" | tail -${TAIL:-20}
grep -a '^MIX t=' "$S" | grep -aq 'cmd=.*firefox' && ck "stream pid belongs to a firefox process" ok || ck "stream pid belongs to a firefox process" no
grep -a '^MIX t=' "$S" | tail -1 | grep -aqE 'peakmax=[1-9][0-9]*' && ck "stream peak above zero" ok || ck "stream peak above zero" no
grep -aq '^MIX DONE .* enough=1' "$S" && ck "8 s of audio flowed" ok || ck "8 s of audio flowed" no
for codec in opus aac; do
    grep -aqE "FXA (tick|ended) $codec ([5-9]|1[0-9])" "$S" && ck "$codec position advances past 5 s" ok || ck "$codec position advances past 5 s" no
done
! grep -aq 'Scudo ERROR' "$S" && ck "no allocator map failure" ok || ck "no allocator map failure" no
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
