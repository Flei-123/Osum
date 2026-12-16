#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/touchlenovo/run.sh -- real Lenovo ThinkBook 15 G4 ABA (21DL) DSDT + SSDTs: the SYNA2BA6 touchpad through AML.
# Firmware side is the real table (captured from the Windows registry copy, tools/acpi/real/lenovo-21dl); the AMD
# DesignWare controller at 0xFEDC2000 is the software model of `i2camdsim`. NOT proven here: the real silicon, the real
# BIOS data (TPID), the GPIO attention line.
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
python3 -I tools/acpi/prep_corpus.py "$REAL" "$TMPD/prep" > /dev/null
TABLES=""
for f in "$TMPD"/prep/*.aml; do TABLES="$TABLES -acpitable file=$f"; done
run() { # name [words]
    local name=$1 words=${2:-"i2camdsim ecsim nokbd noring3 nofs"}
    # RAM must cover the NVS addresses of the table (above 3 GiB): lift the below-4G limit.
    timeout 120 $QEMU_X86 -machine pc,max-ram-below-4g=3584M -kernel "$IMG" -m 4096 -append "$words" \
        -serial "file:$TMPD/$name.txt" -display none -no-reboot $TABLES \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}
echo "== 1. real DSDT + SSDTs: PCI0._INI -> \OSTP detects the OS, the touchpad nodes are read, the simulated controller binds the touchpad"
RC=$(run real); eq "run ends cleanly" 21 "$RC"
eq "8 PNP0C50 nodes found, all listed" 8 "$(count real '^aml[0-9] ')"
eq "a PCI root bridge _INI ran (pciini>=1)" 1 "$(count real '^aml_ini .* pciini=[1-9]')"
# The serial `inputdevs:` dump is cut at 3000 bytes, so the counts over all 8 nodes read the complete `aml*` dump.
# \OSTP: `If (CondRefOf (\_OSI)) { ... If (_OSI ("Linux")) ... } Else { \_OS ... TPOS = 4 }`; the Else used to run after the taken If.
eq "OS detection took the _OSI branch: every _STA reads TPOS=0x0070 (not 0x0004)" 8 "$(count real '^aml_trace[0-9] lost=[0-9]* .*TPOS=0x0070')"
eq "TPDD (SYNA2BA6): _CRS names controller 0, slave 0x2c, _DSM names descriptor register 0x20" 1 "$(count real '^i2chid: aml cand=[0-9]* ctrl=0 adr=0x2c hreg=0x20$')"
eq "TPDD record carries the GPIO pin 144 (0x90) and I2CA as controller 0" 1 "$(count real '^inputdevs: aml[0-9] .*I2CA\.TPDD .* adr=0x002c hreg=0x0020 res=1 ctrl=0 pin=144 ')"
eq "touchpad bound via AML on controller 0, adr 0x2c" 1 "$(count real '^inputdevs: dev[0-9] ctrl=0 adr=0x2c .* via=aml ')"
# The BIOS byte TPID (OGNS, 0xCDF3BF19, above 3 GiB) does not reach the AML read in this QEMU setup (reads 0), so no variant
# answers _STA and the AMD read of the absent nodes does the binding. What TPID is on the real device is still open.
eq "no variant selected (TPID reads 0): every listed node was read anyway (forced=1)" 8 "$(count real '^aml[0-9] .* sta=0x0000 .*forced=1 ')"
echo "== 2. counter-check: no simulated controller (no i2camdsim word)"
RC=$(run nosim "ecsim nokbd noring3 nofs"); eq "run ends cleanly" 21 "$RC"
eq "nothing is bound" 0 "$(count nosim '^inputdevs: dev[0-9] .* via=aml ')"
echo "touchlenovo: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
