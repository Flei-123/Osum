#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/audioproc/run.sh -- /proc/audio shows the HDA controller, codec identity, output path and every pin default
# (the evidence needed to write per-model quirks), with a no-device counter-proof.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

bash tools/build-kernel.sh "$T/k.mb" > "$T/build.txt" 2>&1 \
    && ok "the kernel builds" || { bad "the kernel does not build"; tail -8 "$T/build.txt"; }

as --64 -o "$T/crt.o" kernel/user/crt.s 2>/dev/null
SPEC="/bin/ /proc/"
for p in sh cat; do
    "$FIRNC" -o "$T/$p.o" "kernel/user/$p.fi" > "$T/$p.log" 2>&1 \
        && ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$T/$p.elf" "$T/crt.o" "$T/$p.o" 2>/dev/null \
        && SPEC="$SPEC /bin/$p=$T/$p.elf" || bad "$p does not build"
done
bash tools/mkfsfi/mkfs.sh build "$T/disk.img" 8192 $SPEC > "$T/mkfs.txt" 2>&1 || bad "mkfs failed"

proc_audio() { # name device-args
    timeout 120 $QEMU_X86 -kernel "$T/k.mb" -m 512 \
        -append "osum nokbd nosched noring3 vfs audio script=/bin/cat /proc/audio;exit" \
        -serial "file:$T/$1.txt" -display none -no-reboot -audiodev none,id=snd0 $2 \
        -drive "file=$T/disk.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
}
has() { grep -qaE "$2" "$T/$1.txt" && ok "$3" || bad "$3 -- /$2/ missing"; }

echo "== 1. QEMU intel-hda + hda-duplex"
proc_audio one "-device intel-hda -device hda-duplex,audiodev=snd0"
has one "^ready 1$" "ready"
has one "^why 0$" "no failure reason"
has one "^statests 0x0*1$" "STATESTS shows codec 0"
has one "^vendor 0x[0-9a-f]+$" "codec vendor id"
has one "^afg [1-9][0-9]*$" "audio function group nid"
has one "^subsys 0x[0-9a-f]{8}$" "codec subsystem id (quirk table key)"
has one "^quirks 0x0*2$" "QEMU codec matches quirk row 1 only"
has one "^quirkops 1$" "one quirk op executed"
has one "^jackpin [0-9]+$" "headphone jack pin line (0 = none on this codec)"
has one "^jackroute [01]$" "jack route line"
has one "^jackplug [01]$" "jack plug line"
has one "^dac [1-9][0-9]*$" "output converter nid"
has one "^pathlen [2-4]$" "path length"
has one "^eapd [01]$" "EAPD state"
has one "^pin [0-9]+ cfg=0x[0-9a-f]{8} caps=0x[0-9a-f]{8} pincap=0x[0-9a-f]{8} amp=0x[0-9a-f]{8}$" "pin default line"

echo "== 2. counter-proof: no audio device"
proc_audio none ""
has none "^ready 0$" "not ready without a controller"
has none "^why [1-9]" "a failure reason is given"
grep -qaE "^(dac|pin [0-9]+ cfg|subsys|quirks)" "$T/none.txt" && bad "codec lines without a codec" || ok "no codec lines without a codec"

echo "== 3. Surface Laptop 4 (10ec:123e) has its own quirk row; /proc/audio exposes the match bits"
grep -q 'SUBSYS_SURFACE_L4: u64 = 0x10ec123e' lib/hdaquirk/quirktab.fi && ok "quirk table keys the Surface subsystem id" || bad "no Surface row in the quirk table"
grep -q 'hda.quirk_rows(state)' kernel/fs/procaudio.fi && ok "/proc/audio prints the matched rows (Surface expects quirks 0x05)" || bad "/proc/audio lost the quirks line"

echo "audioproc: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
