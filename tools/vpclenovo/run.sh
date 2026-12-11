#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vpclenovo/run.sh -- real Lenovo ThinkBook 15 G4 ABA (21DL) DSDT: Fn keys through `VPC2004`.
# Firmware side is the real table (tools/acpi/real/lenovo-21dl). The EC is the software model of `ecsim` extended by a
# command/data mailbox (kernel/acpi/ecsimfw.fi) that answers VPCW(1,cmd) like the Lenovo firmware: answer in VDAT, VCMD cleared.
# NOT proven here: the real EC firmware timing, which bits the keys of this model really raise.
# Usage: bash tools/vpclenovo/run.sh   (VPCLENOVO_IMG=<kernel.mb> skips the build)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
TMPD=$(mktemp -d)
trap '[ -n "${VPCLENOVO_KEEP:-}" ] && cp "$TMPD"/*.txt "$VPCLENOVO_KEEP"/ 2>/dev/null; rm -rf "$TMPD"' EXIT
OK=0; FAIL=0
eq() { if [ "$2" = "$3" ]; then OK=$((OK+1)); printf '  ok    %s (%s)\n' "$1" "$3"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: expected <%s>, got <%s>\n' "$1" "$2" "$3"; fi; }
count() { grep -ac -- "$2" "$TMPD/$1.txt"; }
command -v iasl > /dev/null 2>&1 || { echo "vpclenovo: skipped, iasl missing"; exit 0; }
if [ -n "${VPCLENOVO_IMG:-}" ]; then IMG=$VPCLENOVO_IMG; else IMG="$TMPD/osum.mb"; ./tools/build-kernel.sh "$IMG" > /dev/null || { echo "build failed"; exit 1; }; fi
REAL=tools/acpi/real/lenovo-21dl
python3 -I tools/acpi/prep_corpus.py "$REAL" "$TMPD/prep" > /dev/null
TABLES=""
for f in "$TMPD"/prep/*.aml; do TABLES="$TABLES -acpitable file=$f"; done
run() { # name words -- the kernel keeps pumping (evwait) until the sim prints "ecsim: done"; then QEMU is stopped
    $QEMU_X86 -machine pc,max-ram-below-4g=3584M -kernel "$IMG" -m 4096 -append "$2" \
        -serial "file:$TMPD/$1.txt" -display none -no-reboot $TABLES > /dev/null 2>&1 &
    local qp=$!
    for _ in $(seq 1 100); do grep -aq 'ecsim: done' "$TMPD/$1.txt" 2>/dev/null && break; kill -0 $qp 2>/dev/null || break; sleep 1; done
    sleep 1; kill $qp 2>/dev/null; wait $qp 2>/dev/null
}
echo "== 1. real DSDT: EC _Q04 -> Notify(VPC0,0x80) -> VPCW/VPCR mailbox -> three key events"
run real "acpiev evself evwait blpch ecsim nokbd noring3 nofs"
eq "ecsim ran to its end" 1 "$(count real '^ecsim: done')"
eq "camera key (VPC1 bit 7) read through the mailbox" 1 "$(count real '^vpc: bit7 val=0$')"
eq "microphone mute (VPC2 bit 0 = bit 8)" 1 "$(count real '^vpc: bit8 val=0$')"
eq "brightness bit 4: EC level 6 of max 11" 1 "$(count real '^vpc: bit4 val=6$')"
eq "touchpad bit 5: EC state 1" 1 "$(count real '^vpc: bit5 val=1$')"
# 6/11 = 54 percent; the backlight chain rounds to its level table. Without bit 4 the sim ends at 50 (tools/ecquery).
eq "backlight chain followed the EC level (ends at 60, not 50)" 1 "$(count real '^ecsim: pct=60')"
eq "events reach the hotkey ring (kind vpc, result key)" 4 "$(count real '^vpc 0x0[0-9a-f] key$')"
echo "== 2. counter-check: no EC driver (noec) -> _Q04 never runs"
run noec "acpiev evself evwait blpch ecsim noec nokbd noring3 nofs"
eq "no VPC event" 0 "$(count noec '^vpc: bit')"
echo "vpclenovo: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
