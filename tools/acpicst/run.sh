#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/acpicst/run.sh -- ACPI _CST idle states (kernel/pwr/cstparse.fi + cstate.fi) against SSDTs injected with -acpitable.
# Usage: bash tools/acpicst/run.sh   (ACPICST_IMG=<osum.mb> skips the build; run through /root/jarvis/bin/heavy)
#   1. AMD Zen (-cpu EPYC, family 17h): C1 FFH falls back to HLT (CPUID5 EDX = 0, as on Zen), C2/C3 SystemIO are taken,
#      the governor picks C1 for short and C3 for long predictions, the performance profile caps at C1, and the BSP
#      really enters the deepest state while idling.
#   2. counter-proofs: pre-Zen AMD (qemu64, family 15) drops the C3 SystemIO state (needs ARB_DIS); without ARAT the
#      governor stays in C1; `nocstates`
#      switches the table off; an SSDT without _CST and no SSDT at all give "cst: none".
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
OK=0; FAIL=0
chk() { if [ "$2" = "$3" ]; then OK=$((OK+1)); printf '  ok    %s\n' "$1"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: want <%s> got <%s>\n' "$1" "$2" "$3"; fi; }
if [ -n "${ACPICST_IMG:-}" ]; then IMG=$ACPICST_IMG; else IMG="$D/osum.mb"; ./tools/build-kernel.sh "$IMG" > /dev/null || { echo "build failed"; exit 1; }; fi
for v in cst nocst; do [ -f "tools/acpicst/asl/$v.aml" ] || ( cd tools/acpicst/asl && iasl $v.asl > /dev/null 2>&1 ); done
run() { # name table cpu [extra words]
    local t=(); [ -n "$2" ] && t=(-acpitable "file=tools/acpicst/asl/$2.aml")
    timeout 90 $QEMU_X86 -kernel "$IMG" -m 256 -cpu "$3" -append "acpiev evself nokbd noring3 nofs ${4:-}" "${t[@]}" \
        -serial "file:$D/$1.txt" -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}
line() { grep -a "^cst: $2" "$D/$1.txt" | head -1; }
echo "== 1. AMD Zen (EPYC): _CST with C1 FFH + C2/C3 SystemIO"
chk "run ends cleanly" 21 "$(run zen cst EPYC)"
chk "table: C1 hlt, C2 io 0x414/18us, C3 io 0x415/350us" \
    "cst: states=3 c1=hlt=0x0/1 c2=io=0x414/18 c3=io=0x415/350" "$(line zen states)"
chk "governor: short->C1, long->C3, performance->C1" "cst: pick short=0 long=2 perf=0" "$(line zen pick)"
use=$(line zen use)
echo "  INFO  $use"
deep=$(sed -n 's/.* c2=\([0-9]*\).*/\1/p' <<< "$use")
chk "BSP idle enters the deepest state (c2 index > 0)" 1 "$([ "${deep:-0}" -gt 0 ] && echo 1 || echo 0)"
echo "== 2. counter-proofs"
run old cst qemu64 > /dev/null
chk "pre-Zen AMD: C3 SystemIO dropped" "cst: states=2 c1=hlt=0x0/1 c2=io=0x414/18" "$(line old states)"
run noarat cst EPYC,-arat > /dev/null
chk "no ARAT: LAPIC timer stops in C2/C3, governor stays in C1" "cst: pick short=0 long=0 perf=0" "$(line noarat pick)"
run off cst EPYC nocstates > /dev/null
chk "nocstates: table off" "cst: off nocstates" "$(line off off)"
chk "nocstates: no idle entries counted" "" "$(line off use)"
run nc nocst EPYC > /dev/null
chk "SSDT without _CST: none" "cst: none" "$(line nc none)"
run nt '' EPYC > /dev/null
chk "no SSDT: none" "cst: none" "$(line nt none)"
echo; echo "acpicst: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
