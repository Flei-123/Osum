#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/blchain/run.sh -- backlight fallback chain gate (ACPI _BCM -> Intel PWM -> soft) with counter-proofs. BLCHAIN_IMG=<osum.mb> skips the build.
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
OK=0; FAIL=0
chk() { if [ "$2" = "$3" ]; then OK=$((OK+1)); printf '  ok    %s\n' "$1"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: want <%s> got <%s>\n' "$1" "$2" "$3"; fi; }
. tools/lib/qemu.sh 2>/dev/null
if [ -n "${BLCHAIN_IMG:-}" ]; then IMG=$BLCHAIN_IMG; else IMG="$D/osum.mb"; ./tools/build-kernel.sh "$IMG" > /dev/null || { echo "build failed"; exit 1; }; fi
[ -f tools/blchain/asl/other.aml ] || ( cd tools/blchain/asl && iasl other.asl > /dev/null 2>&1 )
run() { # name words [table]
    local t=(); [ -n "${3:-}" ] && t=(-acpitable "file=$3")
    timeout 60 ${QEMU_X86:-qemu-system-x86_64} -kernel "$IMG" -m 256 -append "acpiev evself $2 nokbd noring3 nofs" "${t[@]}" \
        -serial "file:$D/$1.txt" -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}
g() { grep -ac "$2" "$D/$1.txt"; }
echo "== 1. PCH layout PWM"
chk "run ends cleanly" 21 "$(run pch blpch)"
chk "stage: src=2 pwm=1 lay=1" 1 "$(g pch 'blchain: src2 pct=60 pwm=1 why=0 lay=1')"
chk "100 -> 100 (twice)" 2 "$(g pch 'test p100 src=2 back=100')"
chk "50 -> 50" 1 "$(g pch 'test p50 src=2 back=50')"
chk "0 -> floor 5 (never black)" 1 "$(g pch 'test p0 src=2 back=5')"
chk "panel off: PWM duty 0 (the lid/standby path may go dark)" 1 "$(g pch 'blchain: panel off dark=1 back=0')"
chk "panel on: level restored" 1 "$(g pch 'blchain: panel on back=70')"
chk "Notify 0x86 up 50 -> 60" 1 "$(g pch 'key u60')"
chk "Notify 0x87 down twice -> 40" 1 "$(g pch 'key d40')"
chk "the asked half percent reads back, an Fn key replaces it" 1 "$(g pch 'blchain: asked k105 fnkey=84')"
echo "== 2. CPU layout PWM"
chk "run ends cleanly" 21 "$(run cpu blcpu)"
chk "stage: lay=2" 1 "$(g cpu 'pwm=1 why=0 lay=2')"
chk "50 -> 50" 1 "$(g cpu 'test p50 src=2 back=50')"
echo "== 3. counter-proofs"
chk "implausible period refused (why=5)" 1 "$(run bad 'blpch blbad' >/dev/null; g bad 'pwm=0 why=5 lay=0')"
chk "refused: no write reaches a source" 0 "$(g bad 'src=2')"
chk "blnone: PWM way off (why=6)" 1 "$(run none blnone >/dev/null; g none 'pwm=0 why=6')"
chk "no device, no word: nothing probed, no hang" 21 "$(run bare '')"
echo "== 4. _BCM at another path (DD1F), PWM present, _BCM has no effect"
chk "run ends cleanly" 21 "$(run oth blpch tools/blchain/asl/other.aml)"
chk "ACPI found under PCI0.GFX0.DD1F" 1 "$(g oth 'acpibl: levels=11')"
chk "no-effect detected, PWM takes over" 1 "$(g oth 'test p50 src=2 back=50')"
echo "== 5. _BCM at another path, no PWM: ACPI is used"
chk "run ends cleanly" 21 "$(run oth2 blnone tools/blchain/asl/other.aml)"
chk "src=1 after ACPI write" 1 "$(g oth2 'test p50 src=1 back=50')"
chk "a level between two ACPI steps reads back as asked" 1 "$(g oth2 'blchain: asked k105 fnkey=')"
echo "== 6. PWM registers behind a BAR above the mapped RAM (ivshmem stand-in for the GPU BAR)"
python3 -I - "$D/gpubar" <<'PY'
import struct, sys
buf = bytearray(0x200000)
period = 0x1388
struct.pack_into("<II", buf, 0xC8250, 0x80000000, (period << 16) | (period * 6 // 10))
open(sys.argv[1], "wb").write(buf)
PY
run_bar() { # name barfile
    timeout 60 ${QEMU_X86:-qemu-system-x86_64} -kernel "$IMG" -m 256 -append "acpiev evself bldev nokbd noring3 nofs" \
        -object "memory-backend-file,id=gpubar,share=on,mem-path=$2,size=2M" -device ivshmem-plain,memdev=gpubar \
        -serial "file:$D/$1.txt" -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}
chk "run ends cleanly" 21 "$(run_bar bar "$D/gpubar")"
chk "stage: PWM found behind the high BAR (why=0)" 1 "$(g bar 'blchain: src2 pct=60 pwm=1 why=0 lay=1')"
chk "50 -> 50 through the mapped window" 1 "$(g bar 'test p50 src=2 back=50')"
chk "counter-proof: bldev without the stand-in device finds nothing (why=1)" 1 "$(run nodev bldev >/dev/null; g nodev 'pwm=0 why=1')"
echo "== 7. Gen9+/Gen12 layout (BXT/CNP/TGL): 32-bit FREQ at 0xC8254, DUTY at 0xC8258 (Surface Laptop values)"
mkbar() { # file ctl1 freq duty (hex)
    python3 -I - "$@" <<'PY'
import struct, sys
buf = bytearray(0x200000)
struct.pack_into("<IIII", buf, 0xC8250, int(sys.argv[2], 16), int(sys.argv[3], 16), int(sys.argv[4], 16), 0)
open(sys.argv[1], "wb").write(buf)
PY
}
mkbar "$D/bxt" 80000000 17700 e100
chk "run ends cleanly" 21 "$(run_bar bxt "$D/bxt")"
chk "stage: BXT layout found (lay=3, 60%)" 1 "$(g bxt 'blchain: src2 pct=60 pwm=1 why=0 lay=3')"
chk "100 -> 100 (duty = freq, twice)" 2 "$(g bxt 'test p100 src=2 back=100')"
chk "50 -> 50 through the 32-bit duty" 1 "$(g bxt 'test p50 src=2 back=50')"
chk "0 -> floor 5 (never black)" 1 "$(g bxt 'test p0 src=2 back=5')"
chk "Notify 0x86 up 50 -> 60" 1 "$(g bxt 'key u60')"
mkbar "$D/bxtpol" a0000000 17700 e100
run_bar bxtpol "$D/bxtpol" > /dev/null
chk "polarity bit 29 set: still BXT" 1 "$(g bxtpol 'pwm=1 why=0 lay=3')"
mkbar "$D/bxtz" 80000000 17700 0
run_bar bxtz "$D/bxtz" > /dev/null
chk "duty 0 at boot is plausible (dark panel)" 1 "$(g bxtz 'pwm=1 why=0 lay=3')"
echo "== 8. BXT counter-proofs"
mkbar "$D/bxtdis" 00000000 17700 e100
run_bar bxtdis "$D/bxtdis" > /dev/null
chk "enable bit clear refused (why=5)" 1 "$(g bxtdis 'pwm=0 why=5 lay=0')"
mkbar "$D/bxtbig" 80000000 17700 20000
run_bar bxtbig "$D/bxtbig" > /dev/null
chk "duty above freq refused (why=5)" 1 "$(g bxtbig 'pwm=0 why=5 lay=0')"
mkbar "$D/bxtlow" 80000000 8 4
run_bar bxtlow "$D/bxtlow" > /dev/null
chk "freq below MIN_PERIOD refused (why=5)" 1 "$(g bxtlow 'pwm=0 why=5 lay=0')"
chk "refused: no write reaches a source" 0 "$(g bxtlow 'src=2')"
mkbar "$D/pchkeep" 80000000 13880bb8 0
run_bar pchkeep "$D/pchkeep" > /dev/null
chk "legacy PCH word with DUTY1 = 0 stays PCH (lay=1)" 1 "$(g pchkeep 'pwm=1 why=0 lay=1')"
echo; echo "blchain: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
