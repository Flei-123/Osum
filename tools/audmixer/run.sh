#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/audmixer/run.sh -- per-app mixer model in the kernel: 8 streams, per-stream pid/volume/mute/peak queries, QEMU HDA.
#   heavy bash tools/audmixer/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
. tools/lib/firnenv.sh
export FIRNLIB="$PWD/lib"
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
pass=0
fail=0
ok() { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
no() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }
val() { grep -aoE "^mix_$2=-?[0-9]+" "$1" | tail -1 | grep -oE -- '-?[0-9]+$'; }
eq() { [ "$2" = "$3" ] && ok "$1: $3" || no "$1: got '$3' want '$2'"; }
ge() { [ -n "$3" ] && [ "$3" -ge "$2" ] 2>/dev/null && ok "$1: $3" || no "$1: got '$3' want >= $2"; }
le() { [ -n "$3" ] && [ "$3" -le "$2" ] 2>/dev/null && ok "$1: $3" || no "$1: got '$3' want <= $2"; }

bash tools/build-kernel.sh "$D/k.mb" > "$D/build.txt" 2>&1 && ok "kernel builds" || { no "kernel builds"; head -20 "$D/build.txt"; exit 1; }
as --64 -o "$D/crt.o" kernel/user/crt.s
for p in sh echo ls mixprobe; do
    "$FIRNC" -o "$D/$p.o" "kernel/user/$p.fi" > "$D/$p.log" 2>&1 || { no "$p compiles"; head -10 "$D/$p.log"; continue; }
    ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$D/$p.elf" "$D/crt.o" "$D/$p.o" 2> >(grep -vE 'GNU-stack|deprecated|RWX' >&2)
done
SPEC="/bin/"
for p in sh echo ls mixprobe; do [ -f "$D/$p.elf" ] && SPEC="$SPEC /bin/$p=$D/$p.elf"; done
bash tools/mkfsfi/mkfs.sh build "$D/disk.img" 8192 $SPEC > "$D/mkfs.txt" 2>&1 && ok "disk builds" || { no "disk builds"; head -10 "$D/mkfs.txt"; exit 1; }

run_probe() {
    local n=$1 words=$2
    cp "$D/disk.img" "$D/live-$n.img"
    timeout 240 $QEMU_X86 -kernel "$D/k.mb" -m 512 \
        -append "osum nokbd nosched noproc nofs noring3 $words script=/bin/mixprobe;exit" \
        -serial "file:$D/$n.txt" -display none -no-reboot \
        -audiodev "wav,id=snd0,path=$D/$n.wav,out.frequency=48000,out.channels=2,out.format=s16" \
        -device intel-hda -device hda-duplex,audiodev=snd0 \
        -drive "file=$D/live-$n.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}

echo "== per-app mixer model =="
rc=$(run_probe m1 "audio nosounds")
eq "run ends cleanly" 21 "$rc"
O="$D/m1.txt"
eq "probe reached the end" 1 "$(val "$O" done)"
SELF=$(val "$O" pid_self)
eq "slot a reports the pid of its opener" "$SELF" "$(val "$O" pid_a)"
eq "three distinct slot ids (a=0)" 0 "$(val "$O" id_a)"
eq "slot b" 1 "$(val "$O" id_b)"
eq "slot c" 2 "$(val "$O" id_c)"
eq "slot volume a" 100 "$(val "$O" vol_a)"
eq "slot volume b" 50 "$(val "$O" vol_b)"
eq "slot volume c" 25 "$(val "$O" vol_c)"
eq "slot rate" 48000 "$(val "$O" rate_a)"
eq "three streams open" 3 "$(val "$O" open_count)"
eq "peak a = full level" 16000 "$(val "$O" peak1_a)"
eq "peak b = half level" 8000 "$(val "$O" peak1_b)"
eq "peak c = quarter level" 4000 "$(val "$O" peak1_c)"
ge "frames written to a" 3000 "$(val "$O" frames_a)"
eq "mute flag of c" 1 "$(val "$O" muted_c)"
eq "peak a unchanged after c muted" 16000 "$(val "$O" peak2_a)"
eq "peak b unchanged after c muted" 8000 "$(val "$O" peak2_b)"
eq "peak c silent while muted" 0 "$(val "$O" peak2_c)"
eq "peak a unchanged after b at 0 %" 16000 "$(val "$O" peak3_a)"
eq "peak b silent at volume 0" 0 "$(val "$O" peak3_b)"
eq "eight streams can be open at once" 8 "$(val "$O" opened_total)"
eq "ninth stream is refused (-EBUSY)" -16 "$(val "$O" ninth_rc)"
eq "closing b frees its slot" 7 "$(val "$O" open_after_close)"
eq "slot b reads closed" 0 "$(val "$O" b_open_after_close)"
echo "audmixer: $pass passed, $fail failed"
[ "$fail" = 0 ]
