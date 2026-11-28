#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/alsashim/run.sh <workdir from tools/linuxapps/prep-firefox.sh> -- libasound.so.2 shim (Firn, lib/alsa): a cubeb-alsa style client
# plays a float32 sine through snd_pcm_* and the kernel mixer shows the stream (pid, frames, peak). heavy bash tools/alsashim/run.sh <wd>
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir}
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
pass=0; fail=0
ck() { if [ "$2" = ok ]; then pass=$((pass+1)); echo "  ok   $1"; else fail=$((fail+1)); echo "  FAIL $1"; fi; }
$FIRNC --shared -o "$D/libasound.so.2" lib/alsa/libasound.fi > "$D/build.log" 2>&1 && ck "firnc --shared builds libasound.so.2" ok || { ck "firnc --shared builds libasound.so.2" no; grep -v '^warning' "$D/build.log" | head -20; exit 1; }
n=$(nm -D "$D/libasound.so.2" | grep -c ' T snd_')
[ "$n" -ge 34 ] && ck "at least 34 snd_* symbols exported ($n)" ok || ck "at least 34 snd_* symbols exported ($n)" no
musl-gcc -O1 -Wall -o "$D/client" tools/alsashim/client.c -lm && ck "musl client builds (dynamic)" ok || { ck "musl client builds (dynamic)" no; exit 1; }
export KARGS="osum vfs nokbd nosched noproc nofs fremdtrace audio nosounds"
guest_run() {
    local name=$1 lib=$2
    printf '/alsa/@755\n/alsa/client=%s@755\n/alsa/libasound.so.2=%s@755\n' "$D/client" "$lib" > "$D/$name.extra"
    grep -v '^/etc/inittab' "$WD/fxrun/spec.txt" | cat - "$D/$name.extra" > "$D/$name.spec"
    QEMU_EXTRA="-audiodev wav,id=snd0,path=$D/$name.wav,out.frequency=48000,out.channels=2,out.format=s16 -device intel-hda -device hda-duplex,audiodev=snd0" \
        SPEC="$D/$name.spec" BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-600} bash tools/linuxapps/run.sh "$WD" tools/alsashim/guest.sh "$D/$name" > "$D/$name.log" 2>&1
}
guest_run good "$D/libasound.so.2"
S="$D/good/ser.clean"
[ -n "${KEEP_SERIAL:-}" ] && cp "$S" "$KEEP_SERIAL"
grep -a "^ALSA " "$S" | grep -v " ok " | head -30
grep -aq "^ALSA DONE bad=0" "$S" && ck "guest: client passes, bad=0" ok || ck "guest: client passes, bad=0" no
[ "$(grep -ac '^ALSA ok' "$S")" -ge 25 ] && ck "guest: at least 25 checks ok" ok || ck "guest: at least 25 checks ok" no
grep -aq "^ALSA rc=0" "$S" && ck "guest: client exits 0" ok || ck "guest: client exits 0" no
grep -aq "^ALSA FAIL dlopen" "$S" && grep -aq "^ALSA neg-missing rc=1" "$S" && ck "guest: missing shim refused (counter-proof)" ok || ck "guest: missing shim refused (counter-proof)" no
grep -a "^ALSA stat" "$S"
python3 -I tools/hda/wavcheck.py "$D/good.wav" --hz 440 --rate 48000 --only-rms > "$D/wav.chk" 2>&1
r=$(grep -oE 'rms=[0-9]+' "$D/wav.chk" | grep -oE '[0-9]+$')
[ -n "$r" ] && [ "$r" -gt 1000 ] && ck "host side: the QEMU HDA capture holds the 440 Hz tone (rms=$r)" ok || ck "host side: the QEMU HDA capture holds the 440 Hz tone (rms=${r:-none})" no
rm -rf "$D/m"; mkdir -p "$D/m"; cp -r lib "$D/m/lib"
sed -i 's/const PERIODS_PER_BUFFER: u64 = 4/const PERIODS_PER_BUFFER: u64 = 1/' "$D/m/lib/alsa/libasound.fi"
if cmp -s lib/alsa/libasound.fi "$D/m/lib/alsa/libasound.fi"; then ck "counter-proof: mutation applied" no; else
    FIRNLIB="$D/m/lib" $FIRNC --shared -o "$D/m/libasound.so.2" "$D/m/lib/alsa/libasound.fi" > "$D/m/build.log" 2>&1 || ck "counter-proof: mutant builds" no
    guest_run mutant "$D/m/libasound.so.2"
    grep -aq "^ALSA FAIL wakeups paced" "$D/mutant/ser.clean" && ck "counter-proof: slow timer period makes the client fail the pacing check" ok || ck "counter-proof: slow timer period makes the client fail the pacing check" no
fi
echo "ALSASHIM: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
