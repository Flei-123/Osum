#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate of the sound server: glibc clients (pacat, aplay through alsa-pulse, mpv, SDL3, parec, pactl) play through
# /bin/pulsed in OrientOS under QEMU; the HDA capture must hold every tone and two clients must be mixed.
#   /root/jarvis/bin/heavy bash tools/pulse/run.sh <workdir> [outdir]
# <workdir> keeps the downloads between runs and must stay outside the repository. Env: KERNEL=<image> to skip the
# kernel build. Needs network on the first run.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/pulse
. tools/lib/firnenv.sh
. tools/lib/summary.sh
. tools/linuxapps/glibcroot.sh
. tools/pulse/build.sh
summary_begin PULSE
export FIRNLIB="$PWD/lib"
: "${1:?workdir}"
WD=$(realpath -m "$1")
OUT=$(realpath -m "${2:-$WD/out}")
CACHE=${PULSE_CACHE:-$HOME/.cache/osum-runtime-glibc}
mkdir -p "$WD" "$OUT"
pass=0; fail=0
ck() { if [ "$1" -eq 0 ]; then pass=$((pass + 1)); echo "  ok   $2"; else fail=$((fail + 1)); echo "  FAIL $2"; fi; }
die() { echo "  FAIL  $*"; summary_emit "$pass" $((fail + 1)); exit 1; }

rm -rf "$WD/root" "$WD/glibc"
glibc_root_alpine "$WD/root" || die "alpine root"
# built apart and laid over: the tree build prunes /var and friends, which the Alpine root needs
python3 -I tools/foreignapps/runtime/tree.py "$WD/glibc" --seeds $HERE/test-seeds.tsv --cache "$CACHE" \
    > "$OUT/tree.log" 2>&1 || die "glibc tree (see $OUT/tree.log)"
cp -a -n "$WD/glibc/." "$WD/root/" || die "glibc overlay"
mkdir -p "$WD/root/opt/pulse"
python3 -I $HERE/tones.py make "$WD/root/opt/pulse" || die "tone files"
gcc -O2 -Wall -o "$WD/root/opt/pulse/sdlplay" $HERE/sdlplay.c -ldl -lm || die "sdlplay"
musl-gcc -O2 -static -o "$WD/root/opt/pulse/mixwatch" tools/fxaudio/mixwatch.c || die "mixwatch"
build_pulsed "$OUT/pulsed" "$OUT/pulsed.log" || die "build pulsed (see $OUT/pulsed.log)"
python3 -I tools/linuxapps/mkroot.py "$WD/root" "$WD/spec.txt" --base \
    --tree /usr --tree /lib64 --tree /opt --tree /etc > "$OUT/mkroot.log" 2>&1 || die "mkroot"

# boot NAME GUEST-SCRIPT AUDIODEV: one OrientOS run with an HDA codec on the given QEMU audio backend
boot() {
    rm -rf "$OUT/$1"
    QEMU_EXTRA="-audiodev $3 -device intel-hda -device hda-duplex,audiodev=snd0" \
        SPEC="$WD/spec.txt" EXTRA="/bin/pulsed=$OUT/pulsed@755" \
        BLOCKS=${BLOCKS:-2000000} INODES=${INODES:-40000} TMO=${TMO:-1500} MEM=${MEM:-3072} \
        KARGS="osum vfs nokbd nosched noproc nofs fremdtrace audio nosounds" \
        bash tools/linuxapps/run.sh "$WD" "$2" "$OUT/$1" > "$OUT/$1.log" 2>&1
}
boot run $HERE/guest.sh "wav,id=snd0,path=$OUT/capture.wav,out.frequency=48000,out.channels=2,out.format=s16"
boot record $HERE/guest-record.sh "none,id=snd0"
R="$OUT/record/ser.clean"
S="$OUT/run/ser.clean"
grep -aE '^(PULSE|MIX)' "$S" | head -150
grep -a '^PULSE' "$R" | head -12
python3 -I $HERE/tones.py check "$OUT/capture.wav" | tee "$OUT/tones.txt"

rc() { grep -aq "^PULSE step $1 rc=$2\b" "$S"; echo $?; }
windows() { awk -v want="$1" '$1 == "tone" && $2 == want { sub("windows=", "", $3); print $3 }' "$OUT/tones.txt"; }
heard() { [ "$(windows "$1")" -ge 12 ] 2>/dev/null; echo $?; }

ck "$(grep -aq '^PULSE guest end' "$S"; echo $?)" "guest script ran to the end"
ck "$(grep -aq '^PULSE step noserver rc=0\b' "$S" && echo 1 || echo 0)" "counter-proof: without the server pacat fails"
ck "$(grep -aq '^PULSE info: Server Name: pulseaudio' "$S"; echo $?)" "pactl info reaches the server"
ck "$(grep -aq '^PULSE sinks: 0.*orientos.output' "$S"; echo $?)" "the one sink is listed"
for s in pacat mixsecond mixfirst s24 aplay mpv sdl volplay; do ck "$(rc $s 0)" "$s exits 0"; done
ck "$(heard 440)" "pacat tone in the capture ($(windows 440) windows)"
ck "$(heard 2000)" "24 bit 32 kHz stream converted ($(windows 2000) windows)"
ck "$(heard 660)" "aplay through alsa-pulse ($(windows 660) windows)"
ck "$(heard 880)" "mpv --ao=pulse ($(windows 880) windows)"
ck "$(heard 550)" "SDL3 program ($(windows 550) windows)"
ck "$(grep -aq '^PULSE sdl: sdlplay: driver=pulseaudio' "$S"; echo $?)" "SDL3 uses the pulseaudio driver"
mixed=$(sed -n 's/^mixed .* windows=//p' "$OUT/tones.txt")
ck "$([ "${mixed:-0}" -ge 15 ]; echo $?)" "two clients at once are mixed (${mixed:-0} windows with both tones)"
ck "$(grep -aqE '^MIX .* cmd=(/usr/bin/)?pacat' "$S"; echo $?)" "the mixer stream belongs to the client process, not to the server"
ck "$(grep -aqE '^MIX .* vol=(12|13) ' "$S"; echo $?)" "sink input volume 50 % sets the mixer stream to 12 %"
ck "$(grep -aqE '^PULSE step record rc=[0-9]+ bytes=[1-9][0-9]{4,}' "$R"; echo $?)" "parec records from the microphone path"
ck "$([ "$(grep -ac '^PULSE after: ' "$S")" -eq 0 ]; echo $?)" "no sink input is left behind"
ck "$([ ! -e lib/alsa ]; echo $?)" "no second audio path next to pulsed (lib/alsa stays gone)"
ck "$(grep -aq 'wake up the mainloop' "$S" && echo 1 || echo 0)" "send() on a pipe answers ENOTSOCK (libpulse wake-up works)"
ck "$(grep -aqE 'user fault|panic' "$S" && echo 1 || echo 0)" "no user fault or panic"
summary_emit "$pass" "$fail"
[ "$fail" -eq 0 ]
