#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/i2camd/run.sh -- AMD ACPI-enumerated DesignWare I2C controller (AMDI0010/AMDI0510) -> I2C-HID touchpad.
#
# QEMU has no AMD I2C block. The SSDTs in tools/i2camd/asl describe the firmware side as a ThinkBook-class AMD laptop
# does (controller devices with _HID/_UID/_CRS Memory32Fixed + Interrupt, FMCN timing package, touchpad with PNP0C50 in
# _CID, I2cSerialBus naming the controller by ResourceSource, GpioInt, _DSM). Word `i2camdsim` puts the software
# DesignWare model behind the controller at base 0xFEDC2000 only; everything else (namespace walk, _HID match, _STA,
# _CRS parse, ResourceSource resolution, timing, probe, HID parse, reports) is the production path.
# NOT proven here: the real AMD silicon (clock, power gating, GPIO interrupt) -- see docs/hwsnap.md for the real dump.
#
# Usage: bash tools/i2camd/run.sh   (I2CAMD_IMG=<kernel.mb> skips the build)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
export FIRNLIB="$PWD/lib"
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
OK=0; FAIL=0
eq() { if [ "$2" = "$3" ]; then OK=$((OK+1)); printf '  ok    %s (%s)\n' "$1" "$3"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: expected <%s>, got <%s>\n' "$1" "$2" "$3"; fi; }
if [ -n "${I2CAMD_IMG:-}" ]; then IMG=$I2CAMD_IMG; else IMG="$TMPD/osum.mb"; ./tools/build-kernel.sh "$IMG" > /dev/null || { echo "build failed"; exit 1; }; fi
for f in amd amd_off amd_badsrc amd_reg amd_reg_noregion amd_reg_gpio amd_forced amd_forced_nodev amd_forced_mixed amd_ini amd_ini_nobridge amd_elsenest; do
    [ -f tools/i2camd/asl/$f.aml ] || ( cd tools/i2camd/asl && iasl $f.asl > /dev/null 2>&1 )
done
run() { # name cmdline [aml]
    local tbl=()
    [ -n "${3:-}" ] && tbl=(-acpitable "file=tools/i2camd/asl/$3.aml")
    timeout 60 $QEMU_X86 -kernel "$IMG" -m 256 -append "$2" "${tbl[@]}" -serial "file:$TMPD/$1.txt" -display none -no-reboot \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}
field() { # file key line-prefix
    grep -a "^$3" "$1" | head -1 | sed -n "s/.* $2=\([^ ]*\).*/\1/p"
}
echo "== 1. firmware as an AMD laptop describes it (amd.aml)"
RC=$(run amd "i2camdsim nokbd noring3 nofs" amd); eq "run ends cleanly" 21 "$RC"
A="$TMPD/amd.txt"
L=$(grep -a '^amdsim: amd=' "$A")
eq "2 DesignWare controller devices found (AMDI0010 + AMDI0510; AMDI0030 GPIO is not a controller)" 2 "$(echo "$L" | sed 's/.*amd=\([0-9]*\).*/\1/')"
eq "exactly 1 registered (I2CB has no DesignWare register file)" 1 "$(echo "$L" | sed 's/.* ctrls=\([0-9]*\).*/\1/')"
eq "touchpad found through ResourceSource -> controller" 1 "$(echo "$L" | sed 's/.* devs=\([0-9]*\).*/\1/')"
eq "no abort, no timeout" "0 0" "$(echo "$L" | sed 's/.* aborts=\([0-9]*\) timeouts=\([0-9]*\).*/\1 \2/')"
eq "AML candidate: ctrl 0, adr 0x2c, _DSM reg 0x1" 1 "$(grep -ac '^i2chid: aml cand=0 ctrl=0 adr=0x2c hreg=0x1$' "$A")"
RC=$(run ref "i2csim nokbd noring3 nofs"); eq "reference run (direct controller) ends cleanly" 21 "$RC"
R="$TMPD/ref.txt"
REP_REF=$(grep -a '^i2csim: reports=' "$R" | sed 's/.*reports=\([0-9]*\) .*/\1/')
REP_AMD=$(grep -a '^amdsim: reports=' "$A" | sed 's/.*reports=\([0-9]*\).*/\1/')
eq "reports delivered by poll() = direct-controller reference" "$REP_REF" "$REP_AMD"
eq "reports > 0" 1 "$([ "${REP_AMD:-0}" -gt 0 ] && echo 1 || echo 0)"
eq "mouse events identical to the direct-controller reference" "$(grep -a '^hidev: mouse' "$R" | md5sum)" "$(grep -a '^hidev: mouse' "$A" | md5sum)"
eq "mouse events > 0" 1 "$([ "$(grep -ac '^hidev: mouse' "$A")" -gt 0 ] && echo 1 || echo 0)"
grep -aq '^hidev: mouse 0x0 x=0x64 y=0x0 r=0x0' "$A"; eq "+100 px x through the AMD path" 0 $?
grep -aq '^hidev: mouse 0x1 x=0x0 y=0x0 r=0x0' "$A"; eq "left click" 0 $?
eq "FMCN timing from AML written to the controller (123/229)" "123 229" "$(grep -a '^amdsim: hcnt=' "$A" | sed 's/.*hcnt=\([0-9]*\) lcnt=\([0-9]*\).*/\1 \2/')"
echo "== 1b. /proc/inputdevs dump (what hwsnap shows)"
eq "head: 1 ctrl, 1 dev" 1 "$(grep -ac '^inputdevs: i2c_ctrls=1 i2c_devs=1 ' "$A")"
eq "amd lines: 2" 2 "$(grep -ac '^inputdevs: amd[0-9] ' "$A")"
eq "amd0 node I2CA" I2CA "$(field "$A" node 'inputdevs: amd0')"
eq "amd0 hid AMDI0010" AMDI0010 "$(field "$A" hid 'inputdevs: amd0')"
eq "amd0 base" 0xfedc2000 "$(field "$A" base 'inputdevs: amd0')"
eq "amd0 irq from Interrupt resource" 10 "$(field "$A" irq 'inputdevs: amd0')"
eq "amd0 sta (no _STA = 0xf)" 0x0f "$(field "$A" sta 'inputdevs: amd0')"
eq "amd0 has no _PS0 (ps0=0)" 0 "$(field "$A" ps0 'inputdevs: amd0')"
eq "amd0 comp = DesignWare magic" 0x44570140 "$(field "$A" comp 'inputdevs: amd0')"
eq "amd0 timing source aml" aml "$(field "$A" src 'inputdevs: amd0')"
eq "amd1 hid AMDI0510" AMDI0510 "$(field "$A" hid 'inputdevs: amd1')"
eq "amd1 base" 0xfedc3000 "$(field "$A" base 'inputdevs: amd1')"
eq "amd1 comp is not the magic" 1 "$([ "$(field "$A" comp 'inputdevs: amd1')" != 0x44570140 ] && echo 1 || echo 0)"
eq "amd1 timing computed for 150 MHz (127/239)" "127 239" "$(grep -a '^inputdevs: amd1 ' "$A" | sed 's/.* hcnt=\([0-9]*\) lcnt=\([0-9]*\).*/\1 \2/')"
eq "ctrl0 id vendor 0x1022, ACPI marker bdf" 1 "$(grep -ac '^inputdevs: ctrl0 bdf=0xac0000 id=0x10220000 ' "$A")"
eq "dev0 via=aml" 1 "$(grep -ac '^inputdevs: dev0 .* via=aml ' "$A")"
echo "== 1c. GPIO attention line (AMDI0030, GpioInt level/active-low on pin 9, sampled not interrupt-driven)"
eq "GpioInt resolved to AMDI0030 and bound: 1 line, pin 9, level+active-low, output enable cleared" "1 9 3 0" "$(grep -a '^amdsim: gpio lines=' "$A" | sed 's/.*lines=\([0-9]*\) pin=\([0-9]*\) flags=\([0-9]*\) oe=\([0-9]*\).*/\1 \2 \3 \4/')"
eq "idle line: poll skipped, queued report not read" "1 0" "$(grep -a '^amdsim: gate idle' "$A" | sed 's/.*skip=\([0-9]*\) reports=\([0-9]*\).*/\1 \2/')"
eq "line asserted: queued report read" 1 "$(grep -a '^amdsim: gate active' "$A" | sed 's/.*reports=\([0-9]*\).*/\1/')"
eq "dump: gpio0 pin 9" 9 "$(field "$A" pin 'inputdevs: gpio0')"
eq "dump: gpio controller resolved, nothing unmapped" "1 0 0" "$(grep -a '^inputdevs: gpio seen=' "$A" | sed 's/.*seen=\([0-9]*\) unmapped=\([0-9]*\) edge=\([0-9]*\).*/\1 \2 \3/')"
eq "counter-proof: idle line but data on the safety read -> line marked unreliable, report still delivered" "1 1" "$(grep -a '^amdsim: stuck st=' "$A" | sed 's/.*st=\([0-9]*\) reports=\([0-9]*\).*/\1 \2/')"
eq "counter-proof: unreliable line no longer gates the read" 1 "$(grep -a '^amdsim: stuck-after rep=' "$A" | sed 's/.*rep=\([0-9]*\).*/\1/')"
echo "== 2. controller disabled by firmware (_STA = 0)"
RC=$(run off "i2camdsim nokbd noring3 nofs" amd_off); eq "run ends cleanly" 21 "$RC"
O="$TMPD/off.txt"
eq "controller not mapped, nothing registered" "2 0 0" "$(grep -a '^amdsim: amd=' "$O" | sed 's/.*amd=\([0-9]*\) ctrls=\([0-9]*\) devs=\([0-9]*\).*/\1 \2 \3/')"
eq "amd0 sta 0x00, mmio 0" "0x00 0x00000000" "$(field "$O" sta 'inputdevs: amd0') $(field "$O" mmio 'inputdevs: amd0')"
eq "no mouse events" 0 "$(grep -ac '^hidev: mouse' "$O")"
echo "== 3. touchpad names a controller that does not exist"
RC=$(run bad "i2camdsim nokbd noring3 nofs" amd_badsrc); eq "run ends cleanly" 21 "$RC"
B="$TMPD/bad.txt"
eq "controller registered, no device probed" "2 1 0" "$(grep -a '^amdsim: amd=' "$B" | sed 's/.*amd=\([0-9]*\) ctrls=\([0-9]*\) devs=\([0-9]*\).*/\1 \2 \3/')"
eq "no abort, no timeout" "0 0" "$(grep -a '^amdsim: amd=' "$B" | sed 's/.* aborts=\([0-9]*\) timeouts=\([0-9]*\).*/\1 \2/')"
echo "== 3b. _STA depends on a flag that _REG sets (Lenovo/Insyde pattern; ACPICA calls _REG once per scope with a region)"
RC=$(run reg "i2camdsim nokbd noring3 nofs" amd_reg); eq "run ends cleanly" 21 "$RC"
G="$TMPD/reg.txt"
eq "_REG(GenericSerialBus, 1) ran before _STA: touchpad found" "2 1 1" "$(grep -a '^amdsim: amd=' "$G" | sed 's/.*amd=\([0-9]*\) ctrls=\([0-9]*\) devs=\([0-9]*\).*/\1 \2 \3/')"
eq "_PS0 of the controller ran (ps0=1)" 1 "$(field "$G" ps0 'inputdevs: amd0')"
eq "_STA was 0x0f after _REG: the node is present, not forced, and its own _PS0 ran (dps0=1)" "1 0" "$(grep -ac '^inputdevs: aml0 .* sta=0x000f .* dps0=1' "$G") $(grep -ac 'forced=1' "$G")"
eq "one _REG call, none failed" "1 0" "$(grep -a '^inputdevs: aml_ini ' "$G" | sed 's/.* reg=\([0-9]*\) regfail=\([0-9]*\).*/\1 \2/')"
eq "_STA trace names the flag it read" 1 "$(grep -ac '^inputdevs: aml_trace0 lost=0 .*I2CA\.RGUP=0x0001' "$G")"
eq "mouse events delivered" 1 "$([ "$(grep -ac '^hidev: mouse' "$G")" -gt 0 ] && echo 1 || echo 0)"
for v in noregion gpio; do
    RC=$(run reg_$v "i2camdsim nokbd noring3 nofs" amd_reg_$v); eq "$v: run ends cleanly" 21 "$RC"
    N="$TMPD/reg_$v.txt"
    eq "$v: flag never set, _STA stays 0, the touchpad is found only by the forced read" "2 1 1 1" "$(grep -a '^amdsim: amd=' "$N" | sed 's/.*amd=\([0-9]*\) ctrls=\([0-9]*\) devs=\([0-9]*\).*/\1 \2 \3/') $(grep -ac '^inputdevs: aml0 .* sta=0x0000 .* forced=1 ' "$N")"
    eq "$v: trace shows the flag still 0" 1 "$(grep -ac '^inputdevs: aml_trace0 lost=0 .*I2CA\.RGUP=0x0000' "$N")"
done
eq "noregion: _PS0 failed with name-not-found (ps0=256+9)" 265 "$(field "$TMPD/reg_noregion.txt" ps0 'inputdevs: amd0')"
eq "noregion: no _REG call at all" "0 0" "$(grep -a '^inputdevs: aml_ini ' "$TMPD/reg_noregion.txt" | sed 's/.* reg=\([0-9]*\) regfail=\([0-9]*\).*/\1 \2/')"
eq "gpio: _REG(8, 1) called, wrong space for the flag" "1 0" "$(grep -a '^inputdevs: aml_ini ' "$TMPD/reg_gpio.txt" | sed 's/.* reg=\([0-9]*\) regfail=\([0-9]*\).*/\1 \2/')"
echo "== 3c. every PNP0C50 node answers _STA = 0 (ThinkBook symptom): the absent nodes are read only when nothing is present"
amds() { grep -a '^amdsim: amd=' "$1" | sed 's/.*amd=\([0-9]*\) ctrls=\([0-9]*\) devs=\([0-9]*\).*/\1 \2 \3/'; }
RC=$(run forced "i2camdsim nokbd noring3 nofs" amd_forced); eq "run ends cleanly" 21 "$RC"
F="$TMPD/forced.txt"
eq "forced: touchpad found although _STA = 0" "2 1 1" "$(amds "$F")"
eq "forced: node reported with _STA 0x0000, forced=1, no _PS0 (dps0=0)" 1 "$(grep -ac '^inputdevs: aml0 .* sta=0x0000 .* forced=1 dps0=0' "$F")"
eq "forced: AML candidate ctrl 0, adr 0x2c" 1 "$(grep -ac '^i2chid: aml cand=0 ctrl=0 adr=0x2c hreg=0x1$' "$F")"
eq "forced: mouse events delivered" 1 "$([ "$(grep -ac '^hidev: mouse' "$F")" -gt 0 ] && echo 1 || echo 0)"
RC=$(run forced_nodev "i2camdsim nokbd noring3 nofs" amd_forced_nodev); eq "nodev: run ends cleanly" 21 "$RC"
N="$TMPD/forced_nodev.txt"
eq "nodev: nobody answers on 0x2d, no device invented" "2 1 0" "$(amds "$N")"
eq "nodev: node was probed (forced=1) and the NACK is counted without a timeout" "1 1 0" "$(grep -ac '^inputdevs: aml0 .* forced=1 ' "$N") $([ "$(grep -a '^amdsim: amd=' "$N" | sed 's/.* aborts=\([0-9]*\).*/\1/')" -gt 0 ] && echo 1 || echo 0) $(grep -a '^amdsim: amd=' "$N" | sed 's/.* timeouts=\([0-9]*\).*/\1/')"
RC=$(run forced_mixed "i2camdsim nokbd noring3 nofs" amd_forced_mixed); eq "mixed: run ends cleanly" 21 "$RC"
M="$TMPD/forced_mixed.txt"
eq "mixed: one node present (names 0x2d), the absent variant on 0x2c is left alone" "2 1 0" "$(amds "$M")"
eq "mixed: no node forced, only the present node is a candidate" "0 1 0" "$(grep -ac 'forced=1' "$M") $(grep -ac '^i2chid: aml cand=0 ctrl=0 adr=0x2d ' "$M") $(grep -ac '^i2chid: aml cand=.* adr=0x2c ' "$M")"
echo "== 3d. _STA hangs on a variable only the PCI root bridge _INI sets (ThinkBook 15 G4: \_SB.PCI0._INI -> \OSTP -> TPOS)"
RC=$(run ini "i2camdsim nokbd noring3 nofs" amd_ini); eq "run ends cleanly" 21 "$RC"
I="$TMPD/ini.txt"
eq "root bridge _INI ran, touchpad found" "2 1 1" "$(amds "$I")"
eq "one root bridge _INI ran (pciini=1)" 1 "$(grep -ac '^inputdevs: aml_ini .* pciini=1' "$I")"
eq "node present after the retry (sta=0x000f), not forced" "1 0" "$(grep -ac '^inputdevs: aml0 .* sta=0x000f ' "$I") $(grep -ac 'forced=1' "$I")"
eq "_STA trace names the variable it read (TPOS=0x0070)" 1 "$(grep -ac '^inputdevs: aml_trace0 lost=0 .*TPOS=0x0070' "$I")"
RC=$(run ini_nb "i2camdsim nokbd noring3 nofs" amd_ini_nobridge); eq "nobridge: run ends cleanly" 21 "$RC"
J="$TMPD/ini_nb.txt"
eq "nobridge: _INI of a non-bridge is not run (pciini=0), TPOS stays 0, only the forced read finds the touchpad" "2 1 1 1 1" "$(amds "$J") $(grep -ac '^inputdevs: aml_ini .* pciini=0' "$J") $(grep -ac '^inputdevs: aml0 .* sta=0x0000 .* forced=1 ' "$J")"
RC=$(run elsenest "i2camdsim nokbd noring3 nofs" amd_elsenest); eq "elsenest: run ends cleanly" 21 "$RC"
E="$TMPD/elsenest.txt"
eq "elsenest: the Else of a taken If did not run (TPOS=0x0070), node present at once (sta=0x000f), not forced" "2 1 1 1 0" "$(amds "$E") $(grep -ac '^inputdevs: aml_trace0 lost=0 .*TPOS=0x0070' "$E") $(grep -ac 'forced=1' "$E")"
RC=$(run ini_ref "i2camdsim nokbd noring3 nofs" amd); eq "reference: run ends cleanly" 21 "$RC"
eq "a node that is present at once never triggers the retry (pciini=0)" 1 "$(grep -ac '^inputdevs: aml_ini .* pciini=0' "$TMPD/ini_ref.txt")"
echo "== 4. counter-checks"
RC=$(run noaml "i2camdsim i2cnoaml nokbd noring3 nofs" amd); eq "i2cnoaml: run ends cleanly" 21 "$RC"
eq "i2cnoaml: no AML discovery" "0 0 0" "$(grep -a '^amdsim: amd=' "$TMPD/noaml.txt" | sed 's/.*amd=\([0-9]*\) ctrls=\([0-9]*\) devs=\([0-9]*\).*/\1 \2 \3/')"
RC=$(run notbl "i2camdsim nokbd noring3 nofs"); eq "no table: run ends cleanly" 21 "$RC"
eq "no table: nothing found" "0 0 0" "$(grep -a '^amdsim: amd=' "$TMPD/notbl.txt" | sed 's/.*amd=\([0-9]*\) ctrls=\([0-9]*\) devs=\([0-9]*\).*/\1 \2 \3/')"
RC=$(run noword "nokbd noring3 nofs" amd); eq "without the word: run ends cleanly" 21 "$RC"
eq "without the word: no amdsim lines" 0 "$(grep -ac '^amdsim:' "$TMPD/noword.txt")"
echo; echo "i2camd: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
