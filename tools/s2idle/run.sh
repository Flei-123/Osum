#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/s2idle/run.sh -- suspend-to-idle (Modern Standby) gate in QEMU, firmware WITHOUT ACPI S3.
# Usage: bash tools/s2idle/run.sh   (S2IDLE_IMG=<osum.mb> skips the kernel build)
# Three cycles: RTC alarm, power button (system_powerdown), key (sendkey). Devices go to D3 and
# back, LPS0 _DSM calls are read from the debugcon port the SSDT writes to. Counter-proofs:
# s2nod3 (no D3), s2nowake (events ignored), and a firmware WITH S3 must still pick S3.
# Case 9: the 30 s safety cap fires without any wake source, and `s2hold` lifts it.
# Surface cases: LPS0 named only in _CID (asl/pepd.asl), no i8042 (port 0x64 reads 0xFF), and the real
# Surface Laptop 4 tables whose `_S3` sits in a switched-off `If (SS3)`. The lid cycle gate is lid.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh

D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
OK=0; FAIL=0
ok()  { OK=$((OK+1)); printf '  ok    %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL  %s\n' "$1"; }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: want <$2> got <$3>"; fi; }
SSDT=tools/s2idle/asl/lps0.aml
PEPD=tools/s2idle/asl/pepd.aml
[ -f "$SSDT" ] || ( cd tools/s2idle/asl && iasl lps0.asl >/dev/null 2>&1 )
[ -f "$PEPD" ] || ( cd tools/s2idle/asl && iasl pepd.asl >/dev/null 2>&1 )

if [ -n "${S2IDLE_IMG:-}" ]; then IMG=$S2IDLE_IMG; else
    IMG="$D/osum.mb"; ./tools/build-kernel.sh "$IMG" >/dev/null 2>&1 || { echo "kernel build failed"; exit 1; }
fi
dd if=/dev/zero of="$D/nvme.img" bs=1M count=0 seek=64 status=none

log() { [ -f "$D/$1.txt" ] && tr -cd '\11\12\15\40-\176' < "$D/$1.txt"; }
count() { log "$1" | grep -ac "$2"; }
monitor() { echo "$2" | socat -t10 - "UNIX-CONNECT:$D/$1.sock" >/dev/null 2>&1; }
wait_for() { # run pattern count timeout_s
    local i; for i in $(seq 1 $(($4 * 5))); do
        [ "$(count "$1" "$2")" -ge "$3" ] && return 0; sleep 0.2
    done; return 1
}

# run name extra-qemu-args kernel-words : starts QEMU in the background, pid in $PID
start() {
    local name=$1 words=$2; shift 2
    rm -f "$D/$name.txt" "$D/$name.sock" "$D/$name.dbg"
    timeout 150 $QEMU_X86 -kernel "$IMG" -m 256 -smp 2 -append "$words" \
        -global isa-debugcon.iobase=0x402 -debugcon "file:$D/$name.dbg" \
        -drive "file=$D/nvme.img,if=none,id=n0,format=raw" -device nvme,drive=n0,serial=s2 \
        -device intel-hda -device hda-duplex "$@" \
        -serial "file:$D/$name.txt" -display none -no-reboot \
        -monitor "unix:$D/$name.sock,server,nowait" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 "${TABLES[@]}" >/dev/null 2>&1 &
    PID=$!
}
stop() { kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null; }
no_s3=(-global PIIX4_PM.disable_s3=1)
TABLES=(-acpitable "file=$SSDT")

echo "== 1. firmware without S3: three suspend-to-idle cycles =="
start main "s2idle acpiev noring3 nofs" "${no_s3[@]}"
wait_for main "s2idle: sleep cycle=2" 1 60 && { sleep 1; monitor main system_powerdown; }
wait_for main "s2idle: sleep cycle=3" 1 60 && { sleep 1; monitor main "sendkey a"; }
wait_for main "s2idle: result=" 3 60
stop
L=main
chk "firmware without _S3 selects suspend-to-idle" 1 "$(count $L 'sleep: mode=s2idle s3=0')"
chk "three cycles returned 0" 3 "$(count $L 's2idle: result=0')"
chk "cycle 1 woken by the RTC alarm" 1 "$(count $L 'wake cycle=1 cause=rtc')"
chk "cycle 2 woken by the power button" 1 "$(count $L 'wake cycle=2 cause=button')"
chk "cycle 3 woken by a key" 1 "$(count $L 'wake cycle=3 cause=key')"
chk "other core parked, then back online" 3 "$(count $L 's2idle: cores back online=2')"
chk "devices entered D3 (>= 1) in every cycle" 3 "$(log $L | grep -ac 'sleep cycle=[0-9] d3=[1-9]')"
chk "every device that took D3 reports D0 after the wake" 0 "$(log $L | awk '/sleep cycle=/{split($4,a,"=");d=a[2]} /wake cycle=/{split($6,b,"=");if(b[2]!=d)n++} END{print n+0}')"
SEQ_ENTER="M3I3M7I5"; SEQ_LEAVE="I6M8M4I4"
chk "LPS0 entry sequence (screen off, MS entry, Intel entry) x3" 3 "$(grep -ao "$SEQ_ENTER" "$D/main.dbg" | wc -l | tr -d ' ')"
chk "LPS0 exit sequence (Intel exit, MS exit, screen on) x3" 3 "$(grep -ao "$SEQ_LEAVE" "$D/main.dbg" | wc -l | tr -d ' ')"
chk "no hang: the safety timeout never fired" 0 "$(count $L 'cause=timeout')"

echo "== 2. counter-proof s2nod3: the D3 check must catch it =="
start nod3 "s2idle s2nod3 acpiev noring3 nofs" "${no_s3[@]}"
wait_for nod3 "s2idle: result=" 1 60
stop
[ "$(log nod3 | grep -ac 'sleep cycle=1 d3=0')" = 1 ] && ok "the check catches it: d3=0 without the devices in D3" || bad "s2nod3 still reports D3 devices"

echo "== 3. counter-proof s2nowake: events ignored, only the safety timeout ends the sleep =="
start nowake "s2idle s2nowake acpiev noring3 nofs" "${no_s3[@]}"
wait_for nowake "s2idle: sleep cycle=1" 1 60 && { sleep 1; monitor nowake system_powerdown; }
wait_for nowake "s2idle: result=" 1 60
stop
chk "power button ignored, timeout ends the sleep" 1 "$(count nowake 'wake cycle=1 cause=timeout')"
chk "caller sees the no-wake result (4)" 1 "$(count nowake 's2idle: result=4')"

echo "== 4. firmware WITH S3 keeps using S3 (selection by firmware, no forced mode) =="
start withs3 "s3 acpiev noring3 nofs"
wait_for withs3 "sleep: mode=" 1 40
sleep 1
stop
chk "S3 available -> mode s3" 1 "$(count withs3 'sleep: mode=s3 s3=1')"

echo "== 5. Surface-style LPS0: PNP0D80 only in _CID, probed at boot =="
TABLES=(-acpitable "file=$PEPD")
start cid "s2idle acpiev noring3 nofs" "${no_s3[@]}"
wait_for cid "s2idle: result=" 1 60
stop
chk "LPS0 found through _CID (INT33A1 / PNP0D80)" 1 "$(count cid 'sleep: mode=s2idle s3=0 lowpower_s0=[01] lps0=1')"
chk "LPS0 entry sequence through the _CID device" 1 "$(grep -ao "$SEQ_ENTER" "$D/cid.dbg" | head -1 | wc -l | tr -d ' ')"

echo "== 6. no i8042 (port 0x64 floats to 0xFF): no phantom key wake =="
TABLES=(-acpitable "file=$SSDT")
start nokbc "s2idle acpiev noring3 nofs" "${no_s3[@]}" -machine pc,i8042=off
wait_for nokbc "s2idle: sleep cycle=2" 1 60 && { sleep 1; monitor nokbc system_powerdown; }
wait_for nokbc "s2idle: sleep cycle=3" 1 60 && { sleep 1; monitor nokbc system_powerdown; }
wait_for nokbc "s2idle: result=" 3 60
stop
chk "cycle 1 sleeps until the RTC alarm, not a phantom key" 1 "$(count nokbc 'wake cycle=1 cause=rtc')"
chk "no cycle ended by a key" 0 "$(count nokbc 'cause=key')"

echo "== 7. real Surface Laptop 4 tables: no usable _S3 (only inside If (SS3), SS3=0), PEPD as LPS0, screen-off default =="
python3 -I tools/acpi/prep_corpus.py tools/acpi/real/surface-laptop-4 "$D/sl4" >/dev/null 2>&1
TABLES=()
for f in "$D"/sl4/*.aml; do TABLES+=(-acpitable "file=$f"); done
start sl4 "acpiev noring3 nofs" "${no_s3[@]}"
wait_for sl4 "sleep: mode=" 1 60
sleep 1
stop
# Safe default since the first real lid close hung the installed SL4 in suspend-to-idle: screen off unless s2idleon.
chk "SL4: mode screen_off by default, the switched-off _S3 is not used" 1 "$(count sl4 'sleep: mode=screen_off s3=0')"
chk "SL4: the PEPD (INT33A1, _CID PNP0D80) is the LPS0 device" 1 "$(count sl4 'sleep: mode=.* lps0=1')"

echo "== 8. sleep longer than the hang threshold (nmihard=2, PMU watchdog): no false hard-self on wake =="
# The first lid close on the installed Surface Laptop 4 woke into a hard-self "hang": the last heartbeat before the
# sleep was as old as the sleep, and the resume path runs with interrupts off. Old kernels report the hang here.
start hang "s2idle nmihard=2 acpiev noring3 nofs" "${no_s3[@]}" -cpu host
wait_for hang "s2idle: sleep cycle=2" 1 60 && { sleep 6; monitor hang system_powerdown; }
wait_for hang "s2idle: sleep cycle=3" 1 60 && { sleep 6; monitor hang "sendkey a"; }
wait_for hang "s2idle: result=" 3 60
sleep 3
stop
chk "hang watchdog armed with the PMU" 1 "$(count hang 'hang: on hard=2 .*pmu=1')"
chk "three sleeps of 6 s and more came back" 3 "$(count hang 's2idle: result=')"
chk "no hang detected across the sleeps" 0 "$(count hang 'hang: detected reason')"

echo "== 9. safety cap: a sleep nobody wakes ends after 30 s; s2hold lifts the cap =="
# Tickless sleep had no timer, so the cap never fired and a missed wake hung the machine for good.
SSDT_ONLY=(-acpitable "file=$SSDT")
TABLES=("${SSDT_ONLY[@]}")
start cap "s2idle acpiev noring3 nofs" "${no_s3[@]}"
wait_for cap "s2idle: wake cycle=2 cause=timeout" 1 60
stop
chk "unwoken sleep ends by the safety cap" 1 "$(count cap 'wake cycle=2 cause=timeout')"
start hold "s2idle s2hold acpiev noring3 nofs" "${no_s3[@]}"
wait_for hold "s2idle: sleep cycle=2" 1 60 && sleep 36
chk "s2hold: still asleep after the 30 s cap" 0 "$(count hold 'cause=timeout')"
monitor hold system_powerdown
wait_for hold "s2idle: wake cycle=2 cause=button" 1 20
stop
chk "s2hold: the power button still wakes it" 1 "$(count hold 'wake cycle=2 cause=button')"

echo; echo "s2idle: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
