#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/sam/run.sh -- Surface Aggregator driver against a fake embedded controller (QEMU pci-serial + tools/sam/ec.py).
#
# MEASURES: probe over a real 16550 PIO UART, firmware version request, HID descriptor transfer, event enable, keyboard
# and touchpad reports reaching hidin (counted in /proc/inputdiag), the compact `input:` boot lines.
# DOES NOT MEASURE: the LPSS UART clock, 4 Mbaud polling, the real EC.
# NEGATIVE CONTROLS: mute EC (no answers), corrupted event CRC (all events dropped), boot word `nosam`.
# HIDDEN UART: tools/sam/hidden.sh (SAM_ONLY=hidden runs only that part).
#
# Usage: bash tools/sam/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
D=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$D"' EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh
finish() { [ -n "${SAM_KEEP:-}" ] && cp "$D"/*.klar "$SAM_KEEP"/ 2>/dev/null; echo "SAM: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }

echo "== 1. build =="
PROGS="sh cat echo sleep powerd shutdown"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/b.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/b.txt"; finish; }
if [ -n "${SAM_KERNEL:-}" ]; then
    cp "$SAM_KERNEL" "$D/k0.img"
    ok "kernel given"
else
    ./tools/build-kernel.sh "$D/k0.img" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; finish; }
fi
cat > "$D/s.sh" <<'EOS'
sleep 10
echo ==DIAG==
cat /proc/inputdiag
echo ==POWER==
powerd status
echo ==BAT==
cat /proc/battery
echo ==DRV==
cat /proc/drivers
echo ==END==
EOS
# Poweroff case: give SAM time to come up, then shut down. The kernel logs the SAM notification before the S5 write.
cat > "$D/off.sh" <<'EOS'
sleep 10
echo ==OFF==
shutdown -f
echo ==END==
EOS
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 20000 /lib/ \
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
    $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
    "/t/s.sh=$D/s.sh" "/t/off.sh=$D/off.sh" > "$D/mkfs.txt" 2>&1 || tail -3 "$D/mkfs.txt"

runvm() { # name ec-mode words [script] -- the EC logs its requests to $D/ec-<name>.log
    local name=$1 mode=$2 words=$3 script=${4:-/t/s.sh}
    local sock="$D/ec-$name.sock"
    cp "$D/d.img" "$D/d-$name.img"
    python3 -I tools/sam/ec.py "$sock" "$mode" "$D/ec-$name.log" &
    local epid=$!
    local i=0
    while [ ! -S "$sock" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
    timeout 150 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$D/k0.img" -m 512 \
        -chardev "socket,id=ec,path=$sock,server=off" -device pci-serial,chardev=ec \
        -vga std -append "osum vfs bus gfx wm wig desk wmshell wmdauer wigapp=/bin/sh,$script wighalt=30 r3alle nokbd $words" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
    local qpid=$!
    local w=0
    while [ $w -lt 150 ] && kill -0 "$qpid" 2>/dev/null && ! grep -qa '==END==' "$D/o-$name.txt" 2>/dev/null; do sleep 1; w=$((w+1)); done
    kill "$qpid" 2>/dev/null
    wait "$qpid" 2>/dev/null
    kill "$epid" 2>/dev/null
    wait "$epid" 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}
field() { sed -n "s/.*$2=\([0-9a-fx]*\).*/\1/p" "$1" | head -1; }
diagline() { sed -n '/==DIAG==/,/==END==/p' "$D/$1.klar" | grep "^$2" | head -1; }

echo "== 2. fake EC, driver up =="
runvm ok ok "samsim" &
runvm latetouch latetouch "samsim" &
runvm ptp ptp "samsim" &
runvm off ok "samsim" /t/off.sh &
if [ -z "${SAM_ONLY:-}" ]; then
    runvm mute mute "samsim" &
    runvm badev badevents "samsim" &
    runvm nobat nobat "samsim" &
    runvm nosam ok "samsim nosam" &
    runvm offmute mute "samsim" /t/off.sh &
fi
wait
has "$D/ok.klar" "sam: sam.state 6" "link up and devices set up (state 6)"
has "$D/ok.klar" "sam: sam.fw 0x00030007" "firmware version from the EC"
has "$D/ok.klar" "disp=1" "display-on acknowledged by the EC"
has "$D/ok.klar" "slot=" "device lines present"
has "$D/ok.klar" "input: ps2 present=" "boot line input: ps2"
has "$D/ok.klar" "input: sam state=6 present=1" "boot line input: sam up"
has "$D/ok.klar" "==DIAG==" "script ran"
SAMLINE=$(diagline ok "sam state")
echo "  INFO  $SAMLINE"
case "$SAMLINE" in "sam state=6 present=1"*) ok "inputdiag: sam state 6 present";; *) bad "inputdiag sam line: $SAMLINE";; esac
# A request that waits for a response the EC never sends costs 1.5 s of boot each.
case "$SAMLINE " in *" timeout=0 "*) ok "no request ran into its response timeout";; *) bad "request timeouts during setup: $SAMLINE";; esac
HID=$(diagline ok "hid keys")
KEYS=$(echo "$HID" | sed -n 's/.*keys=\([0-9]*\).*/\1/p')
MOVES=$(echo "$HID" | sed -n 's/.*moves=\([0-9]*\).*/\1/p')
echo "  INFO  $HID"
[ "${KEYS:-0}" -ge 3 ] && ok "keyboard events reach hidin (keys=$KEYS)" || bad "keyboard events: keys=${KEYS:-none}"
[ "${MOVES:-0}" -ge 3 ] && ok "touchpad reports reach hidin (moves=$MOVES)" || bad "touchpad reports: moves=${MOVES:-none}"

DEVLINE=$(diagline ok "sam.dev.3")
echo "  INFO  $DEVLINE"
case "$DEVLINE" in *"state=1"*"retry=0"*) ok "inputdiag: touchpad device line state=1 without retries";; *) bad "touchpad device line: $DEVLINE";; esac
LATELINE=$(diagline latetouch "sam.dev.3")
echo "  INFO  $LATELINE"
case "$LATELINE" in *"state=1"*"retry=1"*|*"state=1"*"retry=2"*) ok "touchpad that answers late is set up by the retry";; *) bad "late touchpad: $LATELINE";; esac
PTPLINE=$(diagline ptp "sam.dev.3")
echo "  INFO  $PTPLINE"
case "$PTPLINE" in *"state=1"*"parse=0"*"retry=0"*) ok "PTP descriptor with five finger collections parses (more than 64 fields)";; *) bad "PTP touchpad line: $PTPLINE";; esac
PTPHID=$(diagline ptp "hid keys")
echo "  INFO  $PTPHID"
PTPTOUCH=$(echo "$PTPHID" | sed -n 's/.*touches=\([0-9]*\).*/\1/p')
[ "${PTPTOUCH:-0}" -ge 3 ] && ok "PTP contact reports reach the pad path (touches=$PTPTOUCH)" || bad "PTP reports: $PTPHID"
# The touchpad path has its own diag line (the `touch dev=` lines are touch screens only): option values, scroll counters.
PADLINE=$(diagline ptp "pad gest")
echo "  INFO  $PADLINE"
case "$PADLINE" in *" scroll=1 speed=100 on=1 gscrl="*" steps="*" fingers="*) ok "inputdiag: pad line shows the touchpad options";; *) bad "pad line: $PADLINE";; esac
BATUPD=$(echo "$SAMLINE" | sed -n 's/.*bupd=\([0-9]*\).*/\1/p')
[ "${BATUPD:-0}" -ge 1 ] && ok "battery published (updates=$BATUPD)" || bad "battery updates=${BATUPD:-none}"
case "$SAMLINE" in *" bat=1 "*) ok "battery present flag";; *) bad "battery flag: $SAMLINE";; esac
POWERLINE=$(sed -n '/==POWER==/,/==END==/p' "$D/ok.klar" | grep "pct=" | head -1)
echo "  INFO  $POWERLINE"
case "$POWERLINE" in *"pct=75"*) ok "powerd status shows 75 % from SAM battery";; *) bad "powerd status: $POWERLINE";; esac
BATLINE=$(sed -n '/==BAT==/,/==DRV==/p' "$D/ok.klar" | grep "present=" | head -1)
echo "  INFO  $BATLINE"
case "$BATLINE" in *"present=1 valid=1 percent=75 state=1 full=40000 rem=30000 bif=1 bst=1"*"source=sam"*) ok "/proc/battery reports SAM battery (75 %, source=sam)";; *) bad "/proc/battery: $BATLINE";; esac

has "$D/ok.klar" "drv=sam-uart src=builtin bind=bound" "/proc/drivers: SAM UART bound to sam-uart"

echo "== 2b. poweroff sends display-off to the EC before the S5 write (Linux ssam_serial_hub_shutdown) =="
has "$D/off.klar" "==OFF==" "poweroff script ran"
has "$D/off.klar" "sam: shutdown display=1" "display-off sent and acknowledged by the EC"
has "$D/off.klar" "power: acpi pm1a=" "poweroff reached the ACPI S5 write"
hasnot "$D/off.klar" "EXCEPTION" "poweroff does not fault"
OFF_AT=$(grep -an "sam: shutdown display=" "$D/off.klar" | head -1 | cut -d: -f1)
S5_AT=$(grep -an "power: acpi pm1a=" "$D/off.klar" | head -1 | cut -d: -f1)
[ -n "$OFF_AT" ] && [ -n "$S5_AT" ] && [ "$OFF_AT" -lt "$S5_AT" ] && ok "display-off comes before the S5 write" || bad "order: display-off line ${OFF_AT:-none}, S5 line ${S5_AT:-none}"
ON_REQ=$(grep -n "tc=0x01 cid=0x16" "$D/ec-off.log" | head -1 | cut -d: -f1)
OFF_REQ=$(grep -n "tc=0x01 cid=0x15" "$D/ec-off.log" | tail -1 | cut -d: -f1)
[ -n "$ON_REQ" ] && [ -n "$OFF_REQ" ] && [ "$ON_REQ" -lt "$OFF_REQ" ] && ok "EC saw display-on, later display-off" || bad "EC request order: on ${ON_REQ:-none}, off ${OFF_REQ:-none}"
[ "$(grep -c "tc=0x01 cid=0x15" "$D/ec-off.log")" = 1 ] && ok "exactly one display-off request" || bad "display-off request count"

[ "${SAM_ONLY:-}" = hidden ] && { . tools/sam/hidden.sh; finish; }
[ -n "${SAM_ONLY:-}" ] && finish
echo "== 3. negative controls =="
has "$D/mute.klar" "sam: sam.state 4" "control mute EC: state 4 (no EC)"
hasnot "$D/mute.klar" "input: sam state=6" "control mute EC: not up"
has "$D/mute.klar" "drv=sam-uart src=builtin bind=failed" "control mute EC: /proc/drivers shows sam-uart failed"
has "$D/badev.klar" "sam: sam.state 6" "control corrupt events: link and setup still fine"
HID2=$(diagline badev "hid keys")
K2=$(echo "$HID2" | sed -n 's/.*keys=\([0-9]*\).*/\1/p')
[ "${K2:-1}" -eq 0 ] && ok "control corrupt events: keys=0" || bad "control corrupt events: keys=${K2:-none}"
has "$D/nobat.klar" "sam: sam.state 6" "control no battery: link and setup fine"
BN=$(sed -n '/==POWER==/,/==END==/p' "$D/nobat.klar" | grep "pct=" | head -1)
case "$BN" in *"pct=75"*) bad "control no battery: pct shown: $BN";; *) ok "control no battery: no percentage";; esac
BATNB=$(sed -n '/==BAT==/,/==DRV==/p' "$D/nobat.klar" | grep "present=" | head -1)
case "$BATNB" in *"present=0 valid=0"*) ok "control no battery: /proc/battery shows present=0";; *) bad "control no battery /proc/battery: $BATNB";; esac
has "$D/offmute.klar" "power: acpi pm1a=" "control mute EC: poweroff still reaches S5"
hasnot "$D/offmute.klar" "sam: shutdown display=" "control mute EC: no shutdown notification without a link"
has "$D/nosam.klar" "sam: sam.state 2" "control nosam: disabled (state 2)"
hasnot "$D/nosam.klar" "sam.fw 0x00030007" "control nosam: EC never asked"
hasnot "$D/nosam.klar" "drv=sam-uart" "control nosam: no sam-uart row bound"
BATNS=$(sed -n '/==BAT==/,/==DRV==/p' "$D/nosam.klar" | grep "present=" | head -1)
case "$BATNS" in *"present=0 valid=0"*) ok "control nosam: /proc/battery shows present=0";; *) bad "control nosam /proc/battery: $BATNS";; esac
. tools/sam/hidden.sh
finish
