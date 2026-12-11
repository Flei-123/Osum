#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/touchlenovo/run.sh -- real Lenovo ThinkBook 15 G4 ABA (21DL) DSDT + SSDTs: the SYNA2BA6 touchpad through AML.
# Firmware side is the real table (captured from the Windows registry copy, tools/acpi/real/lenovo-21dl); the BIOS data
# byte TPID (OGNS region, 0xCDF3BF19) is placed by a QEMU loader and the AMD DesignWare controller at 0xFEDC2000 is the
# software model of `i2camdsim`. NOT proven here: the real silicon, the real BIOS data, the GPIO attention line.
# Usage: bash tools/touchlenovo/run.sh   (TOUCHLENOVO_IMG=<kernel.mb> skips the build)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
export FIRNLIB="$PWD/lib"
TMPD=$(mktemp -d)
# TOUCHLENOVO_KEEP=<dir> copies the serial logs there for debugging.
trap '[ -n "${TOUCHLENOVO_KEEP:-}" ] && cp "$TMPD"/*.txt "$TOUCHLENOVO_KEEP"/ 2>/dev/null; rm -rf "$TMPD"' EXIT
OK=0; FAIL=0
eq() { if [ "$2" = "$3" ]; then OK=$((OK+1)); printf '  ok    %s (%s)\n' "$1" "$3"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: expected <%s>, got <%s>\n' "$1" "$2" "$3"; fi; }
count() { grep -ac -- "$2" "$TMPD/$1.txt"; }
command -v iasl > /dev/null 2>&1 || { echo "touchlenovo: skipped, iasl missing"; exit 0; }
if [ -n "${TOUCHLENOVO_IMG:-}" ]; then IMG=$TOUCHLENOVO_IMG; else IMG="$TMPD/osum.mb"; ./tools/build-kernel.sh "$IMG" > /dev/null || { echo "build failed"; exit 1; }; fi
REAL=tools/acpi/real/lenovo-21dl
cp "$REAL/DSDT" "$TMPD/dsdt.dat"
( cd "$TMPD" && iasl -d dsdt.dat > /dev/null 2>&1 )
python3 -I tools/acpi/prep_corpus.py "$REAL" "$TMPD/prep" > /dev/null
TABLES=""
for f in "$TMPD"/prep/*.aml; do TABLES="$TABLES -acpitable file=$f"; done
run() { # name nvs-assignments...
    local name=$1 loaders
    shift
    mkdir -p "$TMPD/nvs-$name"
    loaders=$(python3 -I tools/touchhp/nvs.py "$TMPD/dsdt.dsl" args "$TMPD/nvs-$name" "$@")
    # RAM must cover 0xCDF3BF19: lift the below-4G limit above it (default 3G ends at 0xC0000000).
    timeout 120 $QEMU_X86 -machine pc,max-ram-below-4g=3584M -kernel "$IMG" -m 4096 -append "i2camdsim ecsim nokbd noring3 nofs" \
        -serial "file:$TMPD/$name.txt" -display none -no-reboot $TABLES $loaders \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}
echo "== 1. real DSDT, BIOS data TPID=4 (Synaptics): \\_SB.PCI0._INI -> \\OSTP sets TPOS, TPDD (SYNA2BA6) answers _STA"
RC=$(run synaptics OGNS.TPID=4); eq "run ends cleanly" 21 "$RC"
eq "8 PNP0C50 nodes found, all listed" 8 "$(count synaptics '^inputdevs: aml[0-9] ')"
eq "a PCI root bridge _INI ran (pciini>=1)" 1 "$(count synaptics '^inputdevs: aml_ini .* pciini=[1-9]')"
eq "TPDD (SYNA2BA6) present: sta=0x000f" 1 "$(count synaptics '^inputdevs: aml[0-9] .*I2CA\.TPDD ini=[0-9] sta=0x000f ')"
eq "the 7 other variants stay absent (sta=0x0000)" 7 "$(count synaptics '^inputdevs: aml[0-9] .* sta=0x0000 ')"
eq "present at once after the retry, nothing forced" 0 "$(count synaptics 'forced=1')"
eq "_STA trace names TPID=0x0004" 1 "$(count synaptics '^inputdevs: aml_trace[0-9] lost=[0-9]* .*TPID=0x0004')"
eq "_CRS: I2C slave 0x2c on controller 0, HID descriptor register 0x20 from _DSM" 1 "$(count synaptics '^i2chid: aml cand=[0-9]* ctrl=0 adr=0x2c hreg=0x20$')"
echo "== 2. counter-check: BIOS data TPID=6 (ELAN06FA variant): TPDF answers, TPDD stays absent"
RC=$(run elan OGNS.TPID=6); eq "run ends cleanly" 21 "$RC"
eq "TPDD absent" 1 "$(count elan '^inputdevs: aml[0-9] .*I2CA\.TPDD ini=[0-9] sta=0x0000 ')"
eq "TPDF present" 1 "$(count elan '^inputdevs: aml[0-9] .*I2CA\.TPDF ini=[0-9] sta=0x000f ')"
eq "no candidate for the Synaptics address 0x2c" 0 "$(count elan '^i2chid: aml cand=[0-9]* ctrl=0 adr=0x2c ')"
eq "candidate for the ELAN address 0x15" 1 "$(count elan '^i2chid: aml cand=[0-9]* ctrl=0 adr=0x15 ')"
echo "== 3. counter-check: BIOS data TPID=0 (no variant selected): nothing present even after the retry, AMD reads the absent nodes"
RC=$(run none OGNS.TPID=0); eq "run ends cleanly" 21 "$RC"
eq "no node present: every listed node is forced (8 of 8)" 8 "$(count none '^inputdevs: aml[0-9] .* sta=0x0000 .* forced=1 ')"
eq "the retry ran and changed nothing (pciini>=1)" 1 "$(count none '^inputdevs: aml_ini .* pciini=[1-9]')"
echo "touchlenovo: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
