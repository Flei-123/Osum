#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/smppark/run.sh -- MADT processors without a CPU table slot are put to sleep (kernel/arch/x86_64/smppark.fi).
# Usage: bash tools/smppark/run.sh   (SMPPARK_IMG=<osum.mb> skips the build; run through /root/jarvis/bin/heavy)
#   1. 16 vCPUs (EPYC, _CST SSDT): 8 spare cores are parked, none fails, the C-state port is the deepest SystemIO state.
#   2. counter-proofs: 8 vCPUs (no spare) print no park line; `nosmp` touches no spare core; no SSDT parks with port 0x0.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
OK=0; FAIL=0
chk() { if [ "$2" = "$3" ]; then OK=$((OK+1)); printf '  ok    %s\n' "$1"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: want <%s> got <%s>\n' "$1" "$2" "$3"; fi; }
if [ -n "${SMPPARK_IMG:-}" ]; then IMG=$SMPPARK_IMG; else IMG="$D/osum.mb"; ./tools/build-kernel.sh "$IMG" > /dev/null || { echo "build failed"; exit 1; }; fi
[ -f tools/acpicst/asl/cst.aml ] || ( cd tools/acpicst/asl && iasl cst.asl > /dev/null 2>&1 )
run() { # name smp table [extra words]
    local t=(); [ -n "$3" ] && t=(-acpitable "file=tools/acpicst/asl/$3.aml")
    timeout 90 $QEMU_X86 -kernel "$IMG" -m 256 -cpu EPYC -smp "$2" -append "evself nokbd noring3 nofs ${4:-}" "${t[@]}" \
        -serial "file:$D/$1.txt" -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
}
line() { grep -a "^smp: parked" "$D/$1.txt" | head -1; }
echo "== 1. 16 vCPUs"
run big 16 cst
chk "8 spare cores parked via the deepest SystemIO port" "smp: parked=8 failed=0 port=0x415" "$(line big)"
chk "the 8 table CPUs still come up" 1 "$(grep -ac "^smp: online=8 of 8" "$D/big.txt" | sed 's/^[1-9].*/1/')"
echo "== 2. counter-proofs"
run small 8 cst
chk "8 vCPUs: nothing to park" "" "$(line small)"
run nosmp 16 cst nosmp
chk "nosmp: spare cores left alone" "" "$(line nosmp)"
run nossdt 16 ''
chk "no _CST: parked with port 0x0 (HLT only)" "smp: parked=8 failed=0 port=0x0" "$(line nossdt)"
echo; echo "smppark: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
