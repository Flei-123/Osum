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
eq "TPD0 and TPL1 (_STA=0 with SDS0=SDS1=0) are listed with sta=0" 2 "$(count good '^inputdevs: aml[0-9]* .*\(I2C0\.TPD0\|I2C1\.TPL1\) ini=[0-9] sta=0x0000 ')"
eq "TPL0 _STA follows TPLE=1" 1 "$(count good '^inputdevs: aml[0-9]* .*I2C0\.TPL0 ini=2 sta=0x0001 ')"
eq "no candidate for the disabled TPD0 (0x20) or TPL1 (0x4c)" 0 "$(count good '^i2chid: aml cand=[0-9]* ctrl=[01] adr=0x\(20\|4c\) ')"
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
eq "Wacom-shaped pen+touch panel (kind 48) bound via AML at 0x0a" 1 "$(count hp0 '^inputdevs: dev[0-9] ctrl=1 adr=0x0a kind=48 .* via=aml ')"
RDLEN=$(grep -a '^inputdevs: dev[0-9] ctrl=1 adr=0x0a ' "$TMPD/hp0.txt" | sed -n 's/.* rdlen=\([0-9]*\).*/\1/p' | head -1)
eq "report descriptor longer than 1 KiB read in full (rdlen=$RDLEN)" 1 "$([ "${RDLEN:-0}" -gt 1024 ] && echo 1 || echo 0)"
eq "descriptor parsed with 43 report ids" 1 "$(count hp0 '^hidrep: dev=[0-9]* ok=1 err=0 .* rids=43 ')"
FIELDS=$(grep -a '^hidrep: dev=[0-9]* ok=1 err=0 .* rids=43 ' "$TMPD/hp0.txt" | sed -n 's/.* felder=\([0-9]*\).*/\1/p' | head -1)
eq "more than 128 fields (fields=$FIELDS)" 1 "$([ "${FIELDS:-0}" -gt 128 ] && echo 1 || echo 0)"
eq "reset sentinel after 3 NACKed reads (4th read)" 1 "$(count hp0 '^inputdevs: ctrl1 .* fail_step=0 .* reset=4 ')"
eq "tap code 5 once" 1 "$(count hp0 '^hidev: touch 0x5 ')"
eq "pen events from the same panel (code 8) >= 2" 1 "$([ "$(count hp0 '^hidev: touch 0x8 ')" -ge 2 ] && echo 1 || echo 0)"
# The panel stays single-contact until the host writes Device Mode = 2 (multi input); 3 (touchpad PTP) is ignored.
eq "Device Mode feature (rid 42) written once with 2" 1 "$(count hp0 '^touchdiag: dev=[0-9]* .* modew=1 moderid=42 modeval=2$')"
eq "two fingers (1 contact per report) scroll: wheel code 7 >= 4" 1 "$([ "$(count hp0 '^hidev: touch 0x7 ')" -ge 4 ] && echo 1 || echo 0)"
eq "pinch gives zoom steps (zoomrad) >= 1" 1 "$([ "$(count hp0 '^hidev: zoomrad ')" -ge 1 ] && echo 1 || echo 0)"
eq "three-finger swipe seen once" 1 "$(count hp0 '^hidev: geste wisch ')"
eq "diag: 3 contacts in one frame, partial frames counted, no palm drops" 1 "$(count hp0 '^touchdiag: dev=[0-9]* .* frames=[0-9]* partial=[1-9][0-9]* maxc=3 .* palm=0 ')"
eq "diag: wheel, pinch and swipe events counted" 1 "$(count hp0 '^touchdiag: dev=[0-9]* .* wheel=[1-9][0-9]* pinch=[1-9][0-9]* swipe=1 ')"
echo "== 5. counter-check: THHA=0x20 but the device only answers at register 0"
RC=$(run hpwrong "touchsim touchhp ecsim nokbd noring3 nofs" HPCF.TPSA=0x0a HPCF.THHA=0x20); eq "run ends cleanly" 21 "$RC"
eq "no device bound at 0x0a" 0 "$(count hpwrong '^inputdevs: dev[0-9] ctrl=1 adr=0x0a ')"
echo "== 6. counter-check: _STA follows firmware (TPLE=0 hides TPL0, SDS0=1 enables TPD0)"
RC=$(run sta "touchsim touchhp ecsim nokbd noring3 nofs" HPCF.TPSA=0x0a HPCF.THHA=0x0 HPCF.TPLE=0 GNVS.SDS0=1); eq "run ends cleanly" 21 "$RC"
eq "TPL0 listed with sta=0" 1 "$(count sta '^inputdevs: aml[0-9]* .*I2C0\.TPL0 ini=[0-9] sta=0x0000 ')"
eq "no candidate at 0x0a" 0 "$(count sta '^i2chid: aml cand=[0-9]* ctrl=1 adr=0xa ')"
eq "TPD0 becomes a candidate at 0x20" 1 "$(count sta '^i2chid: aml cand=[0-9]* ctrl=1 adr=0x20 ')"
echo "== 7. counter-check: panel announces a 4097-byte report descriptor (over RAW_MAX)"
RC=$(run big "touchsim touchhp ecsim nokbd noring3 nofs" HPCF.TPSA=0x0b HPCF.THHA=0x0); eq "run ends cleanly" 21 "$RC"
eq "no device bound at 0x0b" 0 "$(count big '^inputdevs: dev[0-9] ctrl=1 adr=0x0b ')"
eq "descriptor header logged for the rejected parse" 1 "$(count big '^inputdevs: ctrl1 .* hdesc_reg=0x0000 hdesc_len=30 hdesc_ver=0x0100 hdesc_rdlen=4097 ')"
echo "== 8. counter-check: panel never sends the reset sentinel"
RC=$(run stuck "touchsim touchhp ecsim nokbd noring3 nofs" HPCF.TPSA=0x0c HPCF.THHA=0x0); eq "run ends cleanly" 21 "$RC"
eq "reset wait gives up (bounded)" 1 "$(count stuck '^inputdevs: ctrl1 .* reset=timeout ')"
eq "no device bound at 0x0c" 0 "$(count stuck '^inputdevs: dev[0-9] ctrl=1 adr=0x0c ')"
echo "== 9. real Surface Laptop 4 tables: no PNP0C50 device, raw I2cSerialBus descriptors must not be probed (r1375)"
SL4=tools/acpi/real/surface-laptop-4
python3 -I tools/acpi/prep_corpus.py "$SL4" "$TMPD/prep-sl4" > /dev/null
SL4_TABLES=""
for f in "$TMPD"/prep-sl4/*.aml; do SL4_TABLES="$SL4_TABLES -acpitable file=$f"; done
sl4run() {
    local name=$1 words=$2
    timeout 120 $QEMU_X86 -machine pc,max-ram-below-4g=3G -kernel "$IMG" -m 4096 -append "$words" \
        -serial "file:$TMPD/$name.txt" -display none -no-reboot $SL4_TABLES \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}
RC=$(sl4run sl4 "ecsim nokbd noring3 nofs"); eq "run ends cleanly" 21 "$RC"
eq "no AML candidate (MSHW0125/MSHW0184/MSBT are not PNP0C50)" 0 "$(count sl4 '^i2chid: aml cand=')"
eq "raw table scan sees descriptors but the fallback is skipped" 1 "$(count sl4 '^i2chid: raw fallback=skipped slaves=[1-9]')"
echo "== 10. counter-check: i2cnoaml keeps the raw fallback"
RC=$(sl4run sl4old "ecsim nokbd noring3 nofs i2cnoaml"); eq "run ends cleanly" 21 "$RC"
eq "fallback used without the AML namespace walk" 1 "$(count sl4old '^i2chid: raw fallback=used slaves=')"
echo "touchhp: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
