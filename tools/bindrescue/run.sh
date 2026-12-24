#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# A display driver that goes wrong while it takes the boot display over must never need the reset button. The load
# command comes over the bridge, as on the device; the machine restarts by itself and comes back without that driver,
# with a picture and with the bridge helper signed in.
#   hang    the bind polls forever, shortened deadline (nmibind)      -> report "bind"
#   watchdog  the same hang with the TCO watchdog armed (q35)         -> the deadline ends first, report "bind"
#   slow    a healthy bind longer than the hard lockup limit          -> bound, no restart
#   freeze  the CPU stops with interrupts off (2 CPUs)                -> report "hard-peer"
#   fail    the probe fails after moving the scanout away             -> takeover rescue, report "display"
#   counter-proofs: the same failure on a function without the picture does not restart; with nminoreset the screen
#   stays dead, so it is the restart that brings the picture back.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin BINDRESCUE
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
fin() { summary_emit "$pass" "$fail" 56; exit $?; }

for t in qemu-system-x86_64 ip python3 gcc; do
    command -v "$t" >/dev/null 2>&1 || { summary_note "skipped, $t missing"; exit 0; }
done

D=$(mktemp -d)
NS=brescue-$$; V0=brh-$$; V1=brg1
QPORT=$(( 23000 + ($$ % 300) * 2 )); BPORT=$(( QPORT + 1 ))
HOST_IP=10.9.0.1; GUEST_IP=10.9.0.2
QEMU_S=200
TRIAL_MS=150000; BACK_MS=45000; COUNTER_MS=60000
# Generous on purpose: the fake bridge (python in a network namespace) took over ten seconds to start at load 140.
BRIDGE_START_S=60
PEER=""; BRPID=""; QPID=""
CPU=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU=(-cpu host)

cleanup() {
    [ -z "$QPID" ] || kill "$QPID" 2>/dev/null
    [ -z "$PEER" ] || kill "$PEER" 2>/dev/null
    [ -z "$BRPID" ] || kill "$BRPID" 2>/dev/null
    ip netns del "$NS" 2>/dev/null
    ip link del "$V0" 2>/dev/null
    [ -n "${OSUM_KEEP_TMP:-}" ] || rm -rf "$D"
    summary_guard
}
trap cleanup EXIT

echo "== build"
# jsig: the helper signs in with a device key; without it no job ever reaches the guest.
BRIDGE_PROGS="sh cat drvctl jsig" bash tools/bridge/build.sh "$D/br" 0 > "$D/build.txt" 2>&1 \
    && ok "kernel, programs and bridge helper build" || { bad "build"; tail -5 "$D/build.txt"; fin; }
gcc -O2 -o "$D/bridge" tools/net/bridge.c 2> "$D/gcc.txt" || { bad "wire"; head -5 "$D/gcc.txt"; fin; }
python3 tools/hwnet/mkcerts.py "$D/certs" jarvis.test > "$D/certs.txt" 2>&1 || { bad "certificates"; fin; }
for m in dispfail disphang dispfreeze dispslow; do
    bash tools/module/build.sh "$D/$m.omod" --source "module/store/$m.fi" --libdir module/store/testlib > "$D/m-$m.txt" 2>&1 \
        && ok "test driver $m builds" || { bad "test driver $m"; tail -5 "$D/m-$m.txt"; fin; }
done

# package <name> <module> <pci id>
package() {
    python3 tools/drvstore/mkpkg.py build "$D/pk" --name "$1" --module "$D/$2.omod" --rights pci-cfg,mmio \
        --match "pci $3" --bind manual > /dev/null || { bad "package $1"; fin; }
}
package dispfail dispfail 1234:1111
package disphang disphang 1234:1111
package dispfreeze dispfreeze 1234:1111
package dispslow dispslow 1234:1111
# The same failure on a function that does not drive the picture.
package nopicture dispfail 1b36:0005

printf 'nameserver %s\n' "$HOST_IP" > "$D/resolv.conf"
cat > "$D/permissions.conf" <<CONF
transport       = https
servername      = jarvis.test
path            = /bridge/wire
roots           = /etc/ssl/roots.pem
commands        = yes
command_allowed = /bin/drvctl
command_allowed = /bin/cat
read            = /var/jarvis/
read            = /proc/
write           = /var/jarvis/
list            = /var/jarvis/
screenshot      = no
sysinfo         = yes
input           = no
max_output      = 65536
max_file        = 262144
command_timeout = 600
log             = /var/log/jarvisd.log
work_file       = /var/jarvis/output.txt
permit_file     = /var/jarvis/screenshot-permit
CONF
SPEC="$(cat "$D/br/spec.txt") /lib/ /proc/ /dev/ /tmp/ /system/ /lib/mono.ttf=assets/osum-mono.ttf"
SPEC="$SPEC /lib/sans.ttf=assets/osum-sans.ttf /etc/jarvis/permissions.conf=$D/permissions.conf"
SPEC="$SPEC /etc/ssl/roots.pem=$D/certs/ca.pem /etc/resolv.conf=$D/resolv.conf"

# image <disk> <package>: a fresh disk with exactly that package.
image() {
    local f files="/lib/drivers/ /lib/drivers/$2/"
    for f in "$D/pk/$2"/*; do files="$files /lib/drivers/$2/$(basename "$f")=$f"; done
    bash tools/mkfsfi/mkfs.sh build "$1" 32768 $SPEC $files > "$D/mkfs.txt" 2>&1 || { bad "disk image"; tail -4 "$D/mkfs.txt"; fin; }
}

ip netns add "$NS" 2>/dev/null || { summary_note "skipped, no network namespaces"; exit 0; }
ip link add "$V0" type veth peer name "$V1"
ip link set "$V1" netns "$NS"
ip netns exec "$NS" ip addr add $HOST_IP/24 dev "$V1"
ip netns exec "$NS" ip link set "$V1" up
ip netns exec "$NS" ip link set lo up
ip link set "$V0" up
ethtool -K "$V0" tx off rx off tso off gso off gro off >/dev/null 2>&1
ip netns exec "$NS" ethtool -K "$V1" tx off rx off tso off gso off gro off >/dev/null 2>&1
"$D/bridge" "$V0" "$BPORT" "$QPORT" 2> "$D/br.log" & BRPID=$!

# wait_count <file> <text> <n> <seconds>: false when the text did not show up n times in time or the guest is gone.
wait_count() {
    local i=0
    until [ "$(grep -caF -- "$2" "$1" 2>/dev/null)" -ge "$3" ]; do
        [ -z "$QPID" ] || kill -0 "$QPID" 2>/dev/null || { [ "$(grep -caF -- "$2" "$1")" -ge "$3" ]; return; }
        [ $((i += 1)) -le $(($4 * 4)) ] || return 1
        sleep 0.25
    done
}

# boot <name> <disk> <cpus> <kernel words> <helper ms> <job>...: the guest signs in to a fresh fake bridge and runs
# the jobs; a restart ends QEMU (-no-reboot). MACHINE=q35 gives the guest the HP's kind of TCO watchdog; the default
# chipset has none. QEMU lets it reset only with noreboot=false (see tools/wdt).
boot() {
    local name=$1 disk=$2 smp=$3 words=$4 ms=$5 job args=() chipset=(-machine pc)
    shift 5
    for job in "$@"; do args+=(--job "$job"); done
    [ "${MACHINE:-}" != q35 ] || chipset=(-machine q35 -global ICH9-LPC.noreboot=false -watchdog-action reset)
    QPID=""
    [ -z "$PEER" ] || { kill "$PEER" 2>/dev/null; wait "$PEER" 2>/dev/null; }
    : > "$D/peer-$name.log"
    ip netns exec "$NS" python3 tools/bridgerecon/fakebridge.py --cert "$D/certs/good.pem" --key "$D/certs/good.key" \
        --bind "$HOST_IP" --log "$D/peer-$name.log" --stall "$D/stall" "${args[@]}" > "$D/peer-$name.out" 2>&1 &
    PEER=$!
    wait_count "$D/peer-$name.log" READY 1 $BRIDGE_START_S || { bad "$name: fake bridge did not start"; fin; }
    : > "$D/$name.ser"
    timeout $QEMU_S $QEMU_X86 "${CPU[@]}" "${chipset[@]}" -smp "$smp" -m 512 -kernel "$D/br/k.mb" \
        -append "osum vfs $words gfx nocursor nokbd nosched nofs noring3 nic nip=$GUEST_IP/24 ngw=$HOST_IP nsvc=0 nwait=0 script=jarvisd -v -t $ms;exit" \
        -serial "file:$D/$name.ser" -display none -no-reboot -vga std -device pci-testdev \
        -drive "file=$disk,format=raw,if=ide,index=0" \
        -netdev "socket,id=n0,udp=127.0.0.1:$BPORT,localaddr=127.0.0.1:$QPORT" \
        -device e1000,netdev=n0,mac=52:54:00:cc:dd:ee -monitor "unix:$D/$name.sock,server,nowait" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/$name.qemu" 2>&1 &
    QPID=$!
}

# screen <name>: dead, picture or blank (screen_state.py) on the running guest.
screen() {
    python3 -I compat/linuxkpi/hosttest/screen.py dump "$D/$1.sock" "$D/$1.ppm" >/dev/null 2>&1
    python3 -I tools/bindrescue/screen_state.py "$D/$1.ppm" 2>/dev/null || echo none
}

report_of() {
    local f
    for f in $(bash tools/mkfsfi/mkfs.sh list "$1" 2>/dev/null | grep -ao '/var/crash/[0-9]*-hang\.txt' | sort -u); do
        bash tools/mkfsfi/mkfs.sh cat "$1" "$f" 2>/dev/null
    done
}

# trial <case> <package> <cpus> <kernel words> <report reason>: load it, the screen goes dead, the machine restarts.
trial() {
    local c=$1 pkg=$2 smp=$3 words=$4 reason=$5 state rc
    echo "== $c: load $pkg"
    image "$D/$c.img" "$pkg"
    boot "$c-a" "$D/$c.img" "$smp" "$words" $TRIAL_MS "/bin/drvctl load $pkg"
    wait_count "$D/peer-$c-a.log" "JOB-SENT" 1 90 && ok "$c: the load command reached the guest" \
        || bad "$c: the bridge helper took no job (not signed in)"
    wait_count "$D/$c-a.ser" "takeover: scanout moved" 1 90 && ok "$c: the driver took the display over" \
        || bad "$c: no takeover"
    state=$(screen "$c-a")
    [ "$state" = dead ] && ok "$c: the screen is dead after the takeover" || bad "$c: screen is '$state', expected dead"
    wait "$QPID"; rc=$?
    # QEMU also ends when the script of the guest finishes: only the reset line proves an unattended restart.
    [ $rc -ne 124 ] && grep -qaF "hang: resetting the box" "$D/$c-a.ser" \
        && ok "$c: the machine restarted by itself" || bad "$c: the hang detector did not restart it (qemu rc=$rc)"
    has "$D/$c-a.ser" "hang: detected reason=$reason cpu=" "$c: the restart cause is $reason"
}

# back <case> <package> <report reason>: the next start of the same disk.
back() {
    local c=$1 pkg=$2 reason=$3 state report
    boot "$c-b" "$D/$c.img" 1 "" $BACK_MS "/bin/drvctl list" "/bin/cat /proc/gpu"
    wait_count "$D/peer-$c-b.log" "RESULT" 2 90 && ok "$c: the bridge helper is online again and answers" \
        || bad "$c: no answer over the bridge after the restart"
    state=$(screen "$c-b")
    [ "$state" = picture ] && ok "$c: the picture is back" || bad "$c: screen is '$state', expected picture"
    has "$D/peer-$c-b.log" "pkg $pkg version=1 rank=10 sig=ok locked" "$c: the driver is locked"
    has "$D/peer-$c-b.log" "owner=kernel" "$c: the kernel paints the screen"
    wait "$QPID"
    hasnot "$D/$c-b.ser" "takeover:" "$c: the driver did not run again"
    report=$(report_of "$D/$c.img")
    grep -qaF "reason: $reason" <<< "$report" && ok "$c: the crash report names $reason" \
        || bad "$c: no crash report with reason $reason"
}

# The screendump of the dead screen has to land before the restart, which a loaded host cannot do in ten seconds.
trial hang disphang 1 "nmibind=30" bind
back hang disphang bind
# q35 has the TCO watchdog the HP has. One CPU: the bind starves it, and the deadline has to come first on its own.
MACHINE=q35 trial watchdog disphang 1 "wdt=36" bind
has "$D/watchdog-a.ser" "wdt: armed chip=1" "watchdog: the chipset watchdog was running"
trial freeze dispfreeze 2 "smpfrueh" hard-peer
back freeze dispfreeze hard-peer
trial fail dispfail 1 "" display
back fail dispfail display

echo "== slow: a healthy start longer than the hard lockup limit"
image "$D/slow.img" dispslow
boot slow "$D/slow.img" 1 "" $COUNTER_MS "/bin/drvctl load dispslow" "/bin/drvctl list"
wait_count "$D/slow.ser" "dispslow: working" 1 90 && ok "slow: the load command reached the guest" || bad "slow: no start"
wait_count "$D/peer-slow.log" "RESULT" 2 90 && ok "slow: the machine keeps running and answers" || bad "slow: no answer"
has "$D/peer-slow.log" "load dispslow ok bound=1" "slow: the driver is bound"
hasnot "$D/slow.ser" "hang: detected" "slow: no hang reported"
wait "$QPID"

echo "== counter-proof: the same failure on a function without the picture"
image "$D/nopicture.img" nopicture
boot nopicture "$D/nopicture.img" 1 "" $COUNTER_MS "/bin/drvctl load nopicture" "/bin/drvctl list"
wait_count "$D/peer-nopicture.log" "RESULT" 2 90 && ok "nopicture: the machine keeps running and answers" \
    || bad "nopicture: no answer"
has "$D/nopicture.ser" "takeover: picture intact" "nopicture: the driver claimed, the picture stayed"
hasnot "$D/nopicture.ser" "display takeover failed" "nopicture: no rescue"
hasnot "$D/nopicture.ser" "hang: detected" "nopicture: no restart"
wait "$QPID"

echo "== counter-proof: without the reset (nminoreset) the screen stays dead"
image "$D/noreset.img" dispfail
boot noreset "$D/noreset.img" 1 "nminoreset" $COUNTER_MS "/bin/drvctl load dispfail" "/bin/drvctl list"
wait_count "$D/noreset.ser" "hang: detected reason=display" 1 90 && ok "noreset: the rescue fired" || bad "noreset: no rescue"
wait_count "$D/peer-noreset.log" "RESULT" 2 60 && ok "noreset: the machine keeps running" || bad "noreset: no answer"
state=$(screen noreset)
[ "$state" = dead ] && ok "noreset: the screen stays dead without the restart" || bad "noreset: screen is '$state'"
hasnot "$D/noreset.ser" "hang: resetting the box" "noreset: no reset"
wait "$QPID"
fin
