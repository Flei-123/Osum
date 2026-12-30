#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/rest/run.sh -- a closed laptop rests (kernel/pwr/rest.fi, nap.fi, restload.fi).
#   /root/jarvis/bin/heavy bash tools/rest/run.sh      (REST_IMG=<osum.mb> skips the kernel build, REST_KEEP=<dir> keeps logs)
# Product path: fake lid closed with `powerd inject`, powerd lid_bat=sleep, desktop loop, sleepmode. The THC touch
# simulation (store module bound to QEMU's edu device) stands for the Surface panel.
#   A lid shut (screen off): touch parks and resumes, klog holds lid and load lines; `restoff` is the counter-proof
#   B lid shut, battery falls to 4 %: the guard shuts the machine down
#   C suspend-to-idle naps: the battery check keeps it awake below the floor, then the same shutdown
#   D hardware ladder: a wake by power button confirms s2idle
# Sleep hang -> watchdog reset: tools/sleeprec/run.sh case E.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
. tools/thc/vm.sh

D=$(mktemp -d)
QPID=""
trap 'kill $QPID 2>/dev/null; rm -rf "$D"' EXIT
OK=0; FAIL=0
ok()  { OK=$((OK+1)); printf '  ok    %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL  %s\n' "$1"; }
log() { tr -cd '\11\12\15\40-\176' < "$D/$1.txt" 2>/dev/null | tr -d '\r'; }
# Not `grep -q`: it closes the pipe early and `pipefail` then reports a found line as missing.
seen()  { log "$1" | grep -a -- "$2" >/dev/null; }
has()   { seen "$1" "$2" && ok "$3" || bad "$3 -- '$2' missing in $1"; }
hasnt() { seen "$1" "$2" && bad "$3 -- '$2' found in $1" || ok "$3"; }

mkdir -p "$D/asl" "$D/bin" "$D/pk"
cp tools/acpiev/asl/laptop.asl tools/s2idle/asl/pepd.asl "$D/asl/"
( cd "$D/asl" && iasl laptop.asl >/dev/null 2>&1 && iasl pepd.asl >/dev/null 2>&1 ) || { echo "iasl failed"; exit 1; }
bash tools/sync/build.sh "$D/bin" 0 sh echo sleep cat powerd > "$D/bin.txt" 2>&1 || { echo "user programs failed"; tail -5 "$D/bin.txt"; exit 1; }
bash tools/thc/build.sh "$D/real" > "$D/thc.txt" 2>&1 || { echo "intelthc package failed"; tail -5 "$D/thc.txt"; exit 1; }
cp "$D/real/intelthc/intelthc.omod" "$D/intelthc.omod"
vm_package "$D/pk" thcsim pci-cfg,mmio,dma,input "pci 1234:11e8"
if [ -n "${REST_IMG:-}" ]; then IMG=$REST_IMG; else
    IMG="$D/osum.mb"; ./tools/build-kernel.sh "$IMG" > "$D/k.txt" 2>&1 || { echo "kernel build failed"; tail -5 "$D/k.txt"; exit 1; }
fi
printf 'lid_bat=sleep\nlid_ac=sleep\nstandby_bat=0\nstandby_ac=0\n' > "$D/power.conf"

disk() { # name script
    printf '%b' "$2" > "$D/$1.sh"
    bash tools/mkfsfi/mkfs.sh build "$D/$1.img" 20000 /lib/ /lib/drivers/ /lib/drivers/thcsim/ $(vm_files "$D/pk" thcsim) \
        "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /etc/ /run/ /tmp/ /t/ /proc/ /dev/ /system/ /var/ \
        "/etc/power.conf=$D/power.conf" "/bin/sh=$D/bin/sh.elf" "/bin/echo=$D/bin/echo.elf" "/bin/sleep=$D/bin/sleep.elf" \
        "/bin/cat=$D/bin/cat.elf" "/bin/powerd=$D/bin/powerd.elf" "/t/s.sh=$D/$1.sh" > "$D/$1.mkfs" 2>&1 \
        || { echo "mkfs $1 failed"; tail -3 "$D/$1.mkfs"; exit 1; }
}

start() { # name words [qemu args...]
    local name=$1 words=$2; shift 2
    timeout 500 $QEMU_X86 -kernel "$IMG" -m 1024 -smp 2 \
        -append "osum vfs bus gfx wm wig desk wmshell wmdauer wigapp=/bin/sh,/t/s.sh wighalt=600 r3alle nokbd acpiev evfake nsvc=0 nwait=0 $words" \
        -acpitable "file=$D/asl/laptop.aml" -acpitable "file=$D/asl/pepd.aml" -device edu -vga std \
        -drive "file=$D/$name.img,format=raw,if=ide,index=0" -serial "file:$D/$name.txt" -display none -no-reboot \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 "$@" >"$D/$name.qemu" 2>&1 &
    QPID=$!
}
wait_line() { # name pattern timeout_s
    local i; for i in $(seq 1 $(($3 * 5))); do
        seen "$1" "$2" && return 0
        kill -0 "$QPID" 2>/dev/null || return 1
        sleep 0.2
    done; return 1
}
stop() {
    kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null; QPID=""
    [ -n "${REST_KEEP:-}" ] && mkdir -p "$REST_KEEP" && cp "$D"/*.txt "$REST_KEEP"/ 2>/dev/null
    return 0
}

NOS3=(-global PIIX4_PM.disable_s3=1)
BOOT='powerd &\nsleep -m 4000\n'
CLOSE='powerd inject 0 77 1 0\n'
OPEN='powerd inject 1 77 1 0\n'

echo "== 0. every pointer path asks the same admission check =="
for fn in report touch_raw; do
    awk -v f="^fn $fn\\(" '$0 ~ f {on=1} on {print} on && /^}/ {exit}' kernel/drv/hid/hidin.fi | grep -aq 'admit(state)' \
        && ok "hidin.$fn goes through admit" || bad "hidin.$fn bypasses the closed-lid gate"
done

echo "== A. lid shut: touch sleeps, background work is logged =="
LIDS="${BOOT}${CLOSE}sleep -m 70000\necho ==CLOSED==\ncat /proc/sleep\n${OPEN}sleep -m 5000\n${CLOSE}sleep -m 5000\n${OPEN}sleep -m 3000\ncat /proc/sleep\necho ==END==\n"
for run in "a:nos2idle" "a0:nos2idle restoff"; do
    name=${run%%:*}
    disk "$name" "$LIDS"
    start "$name" "${run#*:}" "${NOS3[@]}"
    wait_line "$name" "^==END==" 250 || { bad "$name: script did not finish"; tail -3 "$D/$name.qemu"; }
    stop
done
has a "intelthc: parked frames=11" "lid shut: the touch controller is parked after its 11 frames"
has a "intelthc: resumed frames=11" "lid open: the controller comes back, nothing was drained while parked"
[ "$(log a | grep -ac 'intelthc: parked frames=11')" = 2 ] && ok "the second close parks again, no frame was drained in between" || bad "want two parks at frames=11"
has a "rest: lid closed, battery_mwh=" "klog: lid close with battery reading"
has a "rest: lid opened, battery_mwh=" "klog: lid open with battery reading"
has a "rest: load window, battery_mwh=" "klog: load report while shut"
has a "^rest 2" "/proc/sleep: rest level SHUT under the closed lid"
has a "^rest 0" "/proc/sleep: AWAKE again after the lid opened"
hasnt a0 "intelthc: parked" "counter-proof restoff: the controller keeps running"
echo "-- CPU while shut (a) / with restoff (a0) --"
for n in a a0; do echo "[$n]"; log "$n" | grep -a 'rest: load\|rest: cpu' ; done

echo "== B. lid shut, battery falls to 4 %: clean shutdown =="
# 8 -> 4 percent: a bigger jump would be held back by the guard's plausibility filter.
disk b "powerd inject 1 8 1 0\n${BOOT}powerd inject 0 8 1 0\nsleep -m 5000\npowerd inject 0 4 1 0\nsleep -m 200000\necho ==END==\n"
start b "nos2idle" "${NOS3[@]}"
wait_line b "powerd: battery shutdown pct=4" 240; sleep 5; stop
has b "powerd: battery countdown pct=4" "the countdown runs under a closed lid"
has b "powerd: battery shutdown pct=4" "the guard shuts down"
hasnt b "^==END==" "the machine went off before the script ended"

echo "== C. suspend-to-idle naps find the empty battery =="
disk c "powerd inject 1 8 1 0\n${BOOT}powerd inject 0 8 1 0\nsleep -m 8000\npowerd inject 0 4 1 0\nsleep -m 250000\necho ==END==\n"
start c "s2idleon s2hold s2check=15" "${NOS3[@]}"
wait_line c "powerd: battery shutdown pct=4" 300; stop
has c "rest: sleep enter, mode/battery_mwh=" "klog: sleep entry"
has c "rest: sleep wake, cause/battery_mwh=" "klog: the RTC nap ends"
has c "rest: battery low, staying awake" "below the floor no further nap"
has c "powerd: battery shutdown pct=4" "clean shutdown instead of a dead battery"

echo "== D. the ladder confirms s2idle after a wake by hand =="
disk d "${BOOT}${CLOSE}sleep -m 20000\ncat /proc/features\necho ==END==\n"
rm -f "$D/mon"
# The ladder arms one feature per boot, so the other pending ones are switched off here.
start d "feat=s2idle:auto,psr:off,dc:off,vbl:off,xhcirpm:off featfirst wdt=60" -machine q35 -global ICH9-LPC.disable_s3=1 -global ICH9-LPC.noreboot=false \
    -monitor "unix:$D/mon,server,nowait"
if wait_line d "s2idle: sleep cycle=1" 150; then
    sleep 3
    echo system_powerdown | socat -t5 - "UNIX-CONNECT:$D/mon" >/dev/null 2>&1
fi
wait_line d "^==END==" 100; stop
has d "s2idle: wake cycle=1 cause=button" "power button ends the sleep"
has d "feature s2idle maturity=experimental status=confirmed" "the ladder confirmed the feature"

echo; echo "rest: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
