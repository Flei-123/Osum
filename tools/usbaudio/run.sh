#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/usbaudio/run.sh -- USB audio playback through the audio hub in QEMU (qemu-xhci + usb-audio, wav capture).
#
#   bash tools/usbaudio/run.sh
#
# MEASURES: class binding without a test word, hub backend switch to USB, 440 Hz sine arriving in the wav file
#   (frequency, level, no long gaps), unplug during the stream (detach line, no hang), unsupported rate refused.
# CONTROL RUNS: no device, word `noaudio`, mutated lib/uac (packet accounting, rate check) must go red.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
export FIRNLIB="$HERE/lib"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null || { echo "USBAUDIO: skipped, no qemu"; exit 0; }
. tools/lib/firnenv.sh
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
BASE_WORDS="osum nokbd nosched noproc nofs noring3 usb usbpoll audio"
TONE_HZ=440; TONE_PEAK_MIN=20000; TONE_PEAK_MAX=26000

build() { # image [KERNEL_FIRNLIB]
    KERNEL_FIRNLIB="${2:-$HERE/lib}" ./tools/build-kernel.sh "$1" --stufe 0 > "$1.log" 2>&1 || { tail "$1.log"; exit 1; }
}

run() { # name image words wav [extra qemu args...]
    local name=$1 img=$2 words=$3 wav=$4; shift 4
    timeout 120 qemu-system-x86_64 -accel $ACC -kernel "$img" -m 256 \
        -append "$BASE_WORDS $words" -serial "file:$T/$name.txt" -display none -no-reboot \
        -device qemu-xhci,id=x0 -audiodev "wav,id=a0,path=$wav" "$@" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$T/$name.txt" > "$T/$name.klar"
}

tone() { python3 -I tools/usbaudio/wav_tone.py "$1" 2>&1 | tail -1; }
field() { awk -v k="$2" '{for(i=1;i<NF;i++) if($i==k) print $(i+1)}' <<<"$1"; }

mutant_lib() { # name sed-expr
    local L="$T/lib-$1"
    mkdir -p "$L/uac"
    for d in lib/*; do [ "$(basename "$d")" = uac ] || ln -s "$HERE/$d" "$L/$(basename "$d")"; done
    sed -e "$2" lib/uac/uac.fi > "$L/uac/uac.fi"
    cmp -s lib/uac/uac.fi "$L/uac/uac.fi" && { bad "mutant $1: sed changed nothing"; return 1; }
    echo "$L"
}

build "$T/k.img"
DEV=(-device usb-audio,audiodev=a0,id=ua0)

run play "$T/k.img" "audsine audsay" "$T/play.wav" "${DEV[@]}"
P="$T/play.klar"
chk() { grep -aq -- "$2" "$1" && ok "$3" || bad "$3 (missing: $2)"; }
chk "$P" 'usb: audio alt=1 mps=192 rate=48000' "bound by class without a test word, alt 1, 192 byte packets"
if grep -aq 'usb: isoc' "$P"; then bad "test bed driver active without its word"; else ok "test bed driver not active"; fi
R=$(tone "$T/play.wav"); echo "  wav: $R"
hz=$(field "$R" hz); peak=$(field "$R" peak); act=$(field "$R" active_ms); gap=$(field "$R" gap_ms)
[ "${hz:-0}" -ge $((TONE_HZ-4)) ] && [ "${hz:-0}" -le $((TONE_HZ+4)) ] && ok "wav: tone is ${hz} Hz" || bad "wav: tone ${hz:-0} Hz, want $TONE_HZ"
[ "${peak:-0}" -ge $TONE_PEAK_MIN ] && [ "${peak:-0}" -le $TONE_PEAK_MAX ] && ok "wav: peak level $peak" || bad "wav: peak level ${peak:-0}"
[ "${act:-0}" -ge 800 ] && [ "${act:-0}" -le 1300 ] && ok "wav: ${act} ms of tone (1000 ms written)" || bad "wav: ${act:-0} ms of tone"
[ "${gap:-999}" -le 30 ] && ok "wav: widest gap ${gap} ms" || bad "wav: gap ${gap:-999} ms inside the tone"

run rate "$T/k.img" "audsine aud441" "$T/rate.wav" "${DEV[@]}"
R=$(tone "$T/rate.wav"); hz=$(field "$R" hz)
[ "${hz:-0}" -ge $((TONE_HZ-4)) ] && [ "${hz:-0}" -le $((TONE_HZ+4)) ] && ok "unsupported 44100 Hz refused: tone stays ${hz} Hz" || bad "rate switch changed the tone to ${hz:-0} Hz"

run nodev "$T/k.img" "audsine" "$T/nodev.wav"
grep -aq 'usb: audio' "$T/nodev.klar" && bad "nodev: audio line without device" || ok "nodev: no usb audio line"
run noaud "$T/k.img" "audsine noaudio" "$T/noaud.wav" "${DEV[@]}"
grep -aq 'usb: audio alt' "$T/noaud.klar" && bad "noaudio: device still bound" || ok "noaudio: device not bound"

timeout 150 qemu-system-x86_64 -accel $ACC -kernel "$T/k.img" -m 256 \
    -append "$BASE_WORDS usbhold audsine audlong" -serial "file:$T/unplug.txt" -display none -no-reboot \
    -device qemu-xhci,id=x0 -audiodev "wav,id=a0,path=$T/unplug.wav" "${DEV[@]}" \
    -monitor "unix:$T/mon,server,nowait" -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
QPID=$!
for _ in $(seq 1 600); do grep -aq 'usb: audio alt=' "$T/unplug.txt" 2>/dev/null && break; sleep 0.1; done
sleep 2
python3 -I tools/usbaudio/qmp_del.py "$T/mon" ua0
for _ in $(seq 1 600); do kill -0 $QPID 2>/dev/null || break; sleep 0.2; done
kill $QPID 2>/dev/null; wait $QPID 2>/dev/null
tr -cd '\11\12\15\40-\176' < "$T/unplug.txt" > "$T/unplug.klar"
chk "$T/unplug.klar" 'usb: unplug port=[0-9]* driver=usbaudio' "unplug mid-stream: usb layer reports the usbaudio driver gone"
chk "$T/unplug.klar" 'usb: audio detached' "unplug mid-stream: backend detached"
chk "$T/unplug.klar" 'aud: giveup=1' "unplug mid-stream: the boot stream gave up instead of hanging"
grep -aq 'EXCEPTION\|panic' "$T/unplug.klar" && bad "unplug: exception or panic" || ok "unplug: no exception, no panic"

L=$(mutant_lib pkt 's/hz \* (n + 1)/hz * n/') && { build "$T/m1.img" "$L"; run m1 "$T/m1.img" "audsine" "$T/m1.wav" "${DEV[@]}"
    R=$(tone "$T/m1.wav"); hz=$(field "$R" hz)
    [ "${hz:-0}" -ge $((TONE_HZ-4)) ] && [ "${hz:-0}" -le $((TONE_HZ+4)) ] && bad "mutant pkt_frames: tone still ${hz} Hz" || ok "mutant pkt_frames: tone is ${hz:-0} Hz, gate goes red"; }
L=$(mutant_lib rate 's/^fn alt_has_rate(r: u64, i: u64, hz: u64) -> bool {/fn alt_has_rate(r: u64, i: u64, hz: u64) -> bool {\n    return true/') && { build "$T/m2.img" "$L"; run m2 "$T/m2.img" "audsine aud441" "$T/m2.wav" "${DEV[@]}"
    R=$(tone "$T/m2.wav"); hz=$(field "$R" hz)
    [ "${hz:-0}" -ge $((TONE_HZ-4)) ] && [ "${hz:-0}" -le $((TONE_HZ+4)) ] && bad "mutant rate check: tone still ${hz} Hz" || ok "mutant rate check: tone is ${hz:-0} Hz, gate goes red"; }

echo "USBAUDIO: $pass ok, $fail fail"
if [ "$fail" -gt 0 ]; then grep -a "usb\|aud" "$P" | head -20; exit 1; fi
exit 0
