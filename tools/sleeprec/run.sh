#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/sleeprec/run.sh -- r434: a death inside standby is readable after the reset.
#
#   /root/jarvis/bin/heavy bash tools/sleeprec/run.sh
#
# Ring-3 `standby --rtc` in QEMU with more than 1 GiB of RAM, booted from a disk (see tools/s3/run.sh for why).
# A  clean cycle, caller on core 1: comes back, and the boot after a reset reports nothing.
# B  forced panic in several phases, reset: the next boot names the phase and holds the same RIP.
# C  forced triple fault (nothing gets written on the way down): phase and the log of the sleeping kernel.
# D  counter-proof `nosleeprec`: the same death leaves no verdict.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh

TMPD=$(mktemp -d)
trap '[ -n "${SLEEPREC_OUT:-}" ] && { mkdir -p "$SLEEPREC_OUT"; cp "$TMPD"/*.txt "$SLEEPREC_OUT"/ 2>/dev/null; }; rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
num() { local name=$1 value=$2 op=$3 want=$4
    if [ -z "$value" ]; then bad "$name: no number (expected $op $want)"; return; fi
    if [ "$value" -"$op" "$want" ] 2>/dev/null; then ok "$name: $value"
    else bad "$name: $value, expected $op $want"; fi
}
finish() { echo "SLEEPREC: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit; }

EXTRA=()
for w in qemu-system-x86_64 sgdisk mkfs.vfat mcopy socat; do
    command -v "$w" >/dev/null 2>&1 || { echo "SLEEPREC: skipped, $w missing"; exit 0; }
done

RAM_MB=4096
SMP=2
# Generous on purpose: on a loaded host one boot takes about a minute, and every case boots twice.
BOOT_WAIT_S=180
QEMU_LIFE_S=$((BOOT_WAIT_S * 2 + 30))

echo "== build =="
bash tools/bootloader/build-bios.sh "$TMPD/bios" > "$TMPD/bios-build.txt" 2>&1 \
    || { bad "osboot BIOS build"; tail -5 "$TMPD/bios-build.txt"; finish; }
INST="$TMPD/inst"; mkdir -p "$INST"
OUT="$INST" PROGS="sh echo cat ls sleep sync standby crash" APPS="" bash tools/install/build.sh "$INST" > "$TMPD/inst.txt" 2>&1 \
    || { bad "root image"; tail -12 "$TMPD/inst.txt"; finish; }
CRC=$(cat "$INST/quelle.crc")
ok "kernel and root image"

# disk <img> <extra kernel words> <shell script>
disk() {
    local img=$1 esp="$TMPD/esp.img"
    # smpfrueh: the script runs before the SMP boot stage, and a caller on core 1 needs core 1.
    printf 'timeout 0\ndefault 1\nentry s3\nkernel /osum.mb\nmodule /quelle.img\ncmdline osum vfs modfs modcrc=%s nokbd noring3 nofs smpfrueh %s script=%s\n' \
        "$CRC" "$2" "$3" > "$TMPD/osboot.cfg"
    rm -f "$img" "$esp"
    dd if=/dev/zero of="$img" bs=1M count=0 seek=64 status=none
    sgdisk --clear --new=1:2048:+56M --typecode=1:EF00 "$img" >/dev/null 2>&1
    dd if=/dev/zero of="$esp" bs=1M count=56 status=none
    mkfs.vfat -F 32 "$esp" >/dev/null 2>&1
    mcopy -i "$esp" "$TMPD/osboot.cfg" ::/osboot.cfg
    mcopy -i "$esp" "$INST/k.mb" ::/osum.mb
    mcopy -i "$esp" "$INST/quelle.img" ::/quelle.img
    dd if="$esp" of="$img" bs=512 seek=2048 conv=notrunc status=none
    rm -f "$esp"
    python3 tools/bootloader/biosinstall.py "$img" "$TMPD/bios/osboot-stage0.bin" "$TMPD/bios/osboot-stage2.bin" >/dev/null
}

# wait_lines <log> <extended regex> <count> <seconds>
wait_lines() {
    local i n
    for i in $(seq 1 $(($4 * 5))); do
        n=$(grep -aEc "$2" "$1" 2>/dev/null) # empty until QEMU has created the log
        [ "${n:-0}" -ge "$3" ] && return 0
        kill -0 "$PID" 2>/dev/null || return 1
        sleep 0.2
    done
    return 1
}

start() { # <tag>
    LOG="$TMPD/$1.txt"; SOCK="$TMPD/$1.sock"; rm -f "$LOG" "$SOCK"
    timeout "$QEMU_LIFE_S" $QEMU_X86 -m "$RAM_MB" -smp "$SMP" -drive "file=$TMPD/$1.img,format=raw,if=ide,index=0" \
        -drive "file=$INST/ziel.img,format=raw,if=ide,index=1,snapshot=on" \
        -serial "file:$LOG" -display none -vga std -monitor "unix:$SOCK,server,nowait" "${EXTRA[@]}" >/dev/null 2>&1 &
    PID=$!
}
stop() { kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null; }
reset_machine() { echo system_reset | socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1; }

SCRIPT='cat /proc/s3;crash -l;standby --rtc 4;echo after-rtc;sleep 60;exit'
VERDICT='standby: previous sleep'

echo "== A. clean cycle from core $((SMP - 1)) =="
disk "$TMPD/a.img" "sleepfrom=1" "$SCRIPT"
start a
wait_lines "$LOG" '^after-rtc' 1 "$BOOT_WAIT_S"
num "A the caller started on core 1" "$(grep -ac '^sleep: test caller on core 1' "$LOG")" eq 1
num "A standby came back with rc=0" "$(grep -ac 'standby: back, rc=0' "$LOG")" eq 1
num "A no exception" "$(grep -ac 'EXCEPTION' "$LOG")" eq 0
reset_machine
wait_lines "$LOG" '^standby: rtc wake in sec=' 2 "$BOOT_WAIT_S"
num "A second boot reached the shell" "$(grep -ac '^standby: rtc wake in sec=' "$LOG")" ge 2
num "A a sleep that returned leaves no verdict" "$(grep -ac "$VERDICT" "$LOG")" eq 0
num "A /proc/s3 after the reset: prev_phase 0" "$(grep -ac '^prev_phase 0' "$LOG")" ge 2
stop

# kill_in_sleep <tag> <words>: boot, sleep, crash, reset if the crash does not reset on its own, await the next boot.
kill_in_sleep() {
    disk "$TMPD/$1.img" "crashhalt $2" "$SCRIPT"
    start "$1"
    case $2 in
        *sleepfail=*) wait_lines "$LOG" 'EXCEPTION' 1 "$BOOT_WAIT_S"; sleep 3; reset_machine ;;
    esac
    wait_lines "$LOG" '^standby: rtc wake in sec=' 2 "$BOOT_WAIT_S" \
        || bad "$1: the next boot did not reach the shell in ${BOOT_WAIT_S}s"
    stop
}
# The serial exception dump says `rip=0x195d346`, the filed report `rip 0x000000000195d346`.
rip_of() { tr -d '\r' | grep -aoE '(^| )rip[ =]+0x[0-9a-fA-F]+' | head -1 | grep -oE '0x[0-9a-fA-F]+' | sed -E 's/^0x0*/0x/'; }

echo "== B. forced panic per phase, then reset =="
for p in 2 4 6 8 9; do
    kill_in_sleep "p$p" "sleepfail=$p"
    first=$(sed -n '/^\*\*\* EXCEPTION/,$p' "$LOG" | rip_of) # earlier user faults print a rip too
    num "B phase $p: panic in the next boot's verdict" \
        "$(grep -ac "$VERDICT ended in a panic, last phase $p " "$LOG")" eq 1
    num "B phase $p: the report names the phase" "$(grep -ac "^standby phase: $p " "$LOG")" ge 1
    num "B phase $p: /proc/s3 prev_phase" "$(grep -ac "^prev_phase $p\b" "$LOG")" eq 1
    filed=$(sed -n '/^-- the latest report/,$p' "$LOG" | rip_of)
    if [ -n "$first" ] && [ "$first" = "$filed" ]; then ok "B phase $p: filed report holds the panic address $first"
    else bad "B phase $p: address at the panic '$first', in /var/crash '$filed'"; fi
done

echo "== C. forced triple fault: no panic text, the phase and the log survive =="
for p in 4 5; do
    kill_in_sleep "r$p" "sleepreset=$p"
    num "C phase $p: verdict 'did not return'" "$(grep -ac "$VERDICT did not return, last phase $p " "$LOG")" eq 1
    num "C phase $p: filed report names the phase" "$(grep -ac "^standby phase: $p " "$LOG")" ge 1
    num "C phase $p: filed report is the one of the sleeping kernel" \
        "$(grep -ac 'the machine slept and wrote no other report yet' "$LOG")" ge 1
done

echo "== D. counter-proof nosleeprec =="
kill_in_sleep off "nosleeprec sleepreset=4"
num "D the machine died and booted again" "$(grep -ac '^standby: rtc wake in sec=' "$LOG")" ge 2
num "D no verdict without the record" "$(grep -ac "$VERDICT" "$LOG")" eq 0
num "D no filed report" "$(grep -ac '^standby phase: ' "$LOG")" eq 0

echo "== E. a hang inside suspend-to-idle: the watchdog resets, the next boot names the phase =="
# q35 has the TCO watchdog; without ACPI S3 the word `s2idleon` selects suspend-to-idle.
EXTRA=(-machine q35 -global ICH9-LPC.disable_s3=1 -global ICH9-LPC.noreboot=false -watchdog-action reset)
SCRIPT='cat /proc/sleep;standby --rtc 4;echo after-rtc;sleep 60;exit'
disk "$TMPD/e.img" "s2idleon wdt=10 sleephang=4" "$SCRIPT"
start e
wait_lines "$LOG" "$VERDICT did not return" 1 "$BOOT_WAIT_S"
wait_lines "$LOG" '^prev_phase 4' 1 30
num "E the watchdog ended the hang" "$(grep -ac "$VERDICT did not return, last phase 4 " "$LOG")" ge 1
num "E /proc/sleep names the phase" "$(grep -ac '^prev_phase 4' "$LOG")" ge 1
stop

echo "== F. counter-proof wdt=off: the hang stays =="
disk "$TMPD/f.img" "s2idleon wdt=off sleephang=4" "$SCRIPT"
start f
wait_lines "$LOG" "$VERDICT" 1 60
num "F no second boot without the watchdog" "$(grep -ac "$VERDICT" "$LOG")" eq 0
stop

finish
