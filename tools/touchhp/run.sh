#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
export FIRNLIB="$PWD/lib"
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
OK=0; FAIL=0
eq() { if [ "$2" = "$3" ]; then OK=$((OK+1)); printf '  ok    %s (%s)\n' "$1" "$3"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: expected <%s>, got <%s>\n' "$1" "$2" "$3"; fi; }
count() { grep -ac -- "$2" "$TMPD/$1.txt"; }
command -v iasl > /dev/null 2>&1 || { echo "touchhp: skipped, iasl missing"; exit 0; }
if [ -n "${TOUCHHP_IMG:-}" ]; then IMG=$TOUCHHP_IMG; else IMG="$TMPD/osum.mb"; ./tools/build-kernel.sh "$IMG" > /dev/null || { echo "build failed"; exit 1; }; fi
REAL=tools/acpi/real/hp-827d
cp "$REAL/DSDT" "$TMPD/dsdt.dat"
( cd "$TMPD" && iasl -d dsdt.dat > /dev/null 2>&1 )
python3 -I tools/acpi/prep_corpus.py "$REAL" "$TMPD/prep" > /dev/null
TABLES=""
for f in "$TMPD"/prep/*.aml; do TABLES="$TABLES -acpitable file=$f"; done
BASE_NVS="GNVS.OSYS=0x07DF GNVS.SDM0=0 GNVS.GPLI=0x00040007 PNVA.SMD0=2 PNVA.SMD1=2 PNVA.PCHS=2 PNVA.SBRG=0xFD000000 HPCF.TPLE=1"
run() {
    local name=$1 words=$2
    shift 2
    mkdir -p "$TMPD/nvs-$name"
    local loaders
    loaders=$(python3 -I tools/touchhp/nvs.py "$TMPD/dsdt.dsl" args "$TMPD/nvs-$name" $BASE_NVS "$@")
    timeout 120 $QEMU_X86 -machine pc,max-ram-below-4g=3G -kernel "$IMG" -m 4096 -append "$words" \
        -serial "file:$TMPD/$name.txt" -display none -no-reboot $TABLES $loaders \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}
echo "== 1. real HP DSDT, BIOS data TPSA=0x10 THHA=0x20, simulated LPSS 00:15.0/00:15.1"
RC=$(run good "touchsim touchhp ecsim nokbd noring3 nofs" HPCF.TPSA=0x10 HPCF.THHA=0x20); eq "run ends cleanly" 21 "$RC"
eq "aml_ini sees the BIOS values" 1 "$(count good '^inputdevs: aml_ini .* tpsa=0x0010 thha=0x0020 tple=0x0001 ')"
eq "TPL0 _INI ok, adr from TPSA, hid2 from THHA, controller resolved" 1 "$(count good '^inputdevs: aml[0-9]* .*I2C0\.TPL0 ini=2 .* adr=0x0010 .* ctrl=1 .* badr=0x0010 hid2=0x0020$')"
eq "CPD0 resolved on I2C1 (controller 0)" 1 "$(count good '^inputdevs: aml[0-9]* .*I2C1\.CPD0 ini=2 .* adr=0x002c .* ctrl=0 ')"
eq "touch screen bound via AML (ctrl 1, adr 0x10, hreg 0x20)" 1 "$(count good '^i2chid: aml cand=[0-9]* ctrl=1 adr=0x10 hreg=0x20$')"
eq "inputdevs: touch screen via=aml" 1 "$(count good '^inputdevs: dev[0-9] ctrl=1 adr=0x10 kind=16 .* via=aml ')"
eq "tap code 5 once" 1 "$(count good '^hidev: touch 0x5 ')"
eq "drag end code 4 once" 1 "$(count good '^hidev: touch 0x4 ')"
eq "scroll notches (code 7) >= 4" 1 "$([ "$(count good '^hidev: touch 0x7 ')" -ge 4 ] && echo 1 || echo 0)"
echo "== 2. counter-check: BIOS says no panel (TPSA=0)"
RC=$(run nopanel "touchsim touchhp ecsim nokbd noring3 nofs" HPCF.TPSA=0x0 HPCF.THHA=0x20); eq "run ends cleanly" 21 "$RC"
eq "no touch screen candidate" 0 "$(count nopanel '^i2chid: aml cand=[0-9]* ctrl=1 adr=0x10 ')"
eq "no touch events from the screen (code 5)" 0 "$(count nopanel '^hidev: touch 0x5 ')"
echo "== 3. counter-check: simulated LPSS functions not 00:15.x (no touchhp word)"
RC=$(run plain "touchsim ecsim nokbd noring3 nofs" HPCF.TPSA=0x10 HPCF.THHA=0x20); eq "run ends cleanly" 21 "$RC"
eq "no AML candidate resolves a controller" 0 "$(count plain '^i2chid: aml cand=')"
eq "no device bound via AML" 0 "$(count plain '^inputdevs: dev[0-9] .* via=aml ')"
echo "== 4. real HP BIOS data TPSA=0x0a THHA=0 (descriptor register 0 must be honoured)"
RC=$(run hp0 "touchsim touchhp ecsim nokbd noring3 nofs" HPCF.TPSA=0x0a HPCF.THHA=0x0); eq "run ends cleanly" 21 "$RC"
eq "TPL0 hid2 is 0 and the controller resolves" 1 "$(count hp0 '^inputdevs: aml[0-9]* .*I2C0\.TPL0 ini=2 .* adr=0x000a .* ctrl=1 .* hid2=0x0000$')"
eq "AML candidate carries hreg 0 (not none)" 1 "$(count hp0 '^i2chid: aml cand=[0-9]* ctrl=1 adr=0xa hreg=0x0$')"
eq "touch screen bound via AML at 0x0a" 1 "$(count hp0 '^inputdevs: dev[0-9] ctrl=1 adr=0x0a kind=16 .* via=aml ')"
eq "tap code 5 once" 1 "$(count hp0 '^hidev: touch 0x5 ')"
echo "== 5. counter-check: THHA=0x20 but the device only answers at register 0"
RC=$(run hpwrong "touchsim touchhp ecsim nokbd noring3 nofs" HPCF.TPSA=0x0a HPCF.THHA=0x20); eq "run ends cleanly" 21 "$RC"
eq "no device bound at 0x0a" 0 "$(count hpwrong '^inputdevs: dev[0-9] ctrl=1 adr=0x0a ')"
echo "touchhp: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
