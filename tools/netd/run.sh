#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
CASES="${*:-flow static invalid wlan wlanpw wlansaved wlanweak control}"
LEASE=10.0.2.15
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
D=$(mktemp -d)
QPID=""
cleanup() { [ -n "$QPID" ] && kill "$QPID" 2>/dev/null; rm -rf "$D"; }
trap cleanup EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh

mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 sh sleep echo dhcp ping cat netd > "$D/b.txt" 2>&1 || { tail "$D/b.txt"; exit 1; }
./tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.txt" 2>&1 || { tail "$D/k.txt"; exit 1; }

printf 'mode=static\nip=10.0.2.99\nmask=255.255.255.0\ngateway=10.0.2.2\ndns1=10.0.2.3\n' > "$D/static.conf"
printf 'mode=dhcp\n' > "$D/dhcp.conf"
printf 'modus=fest\nip=10.0.2.77\nmaske=255.255.255.0\ngateway=10.0.2.2\n' > "$D/legacy.conf"
printf 'mode=banana\nip=zzz\n' > "$D/broken.conf"
printf 'mode=wlan\n' > "$D/wlan.conf"
printf 'ssid=HoloG\npsk=hunter2hunter2\n' > "$D/saved.wlan"
printf 'ssid=HoloG\npsk=short\n' > "$D/weak.wlan"

snap() { printf 'echo ==SNAP%s==\ncat /run/net.state\necho ==END==\n' "$1"; }
{
    echo 'echo ==START=='
    echo 'netd &'
    echo 'sleep 1'
    snap 0
    echo 'sleep 13'
    snap 1
    echo 'echo ==LINKOFF=='
    echo 'sleep 8'
    snap 2
    echo 'echo ==LINKON=='
    echo 'sleep 25'
    snap 3
    echo 'cat /t/static.conf > /etc/network.conf'
    echo 'sleep 6'
    snap 4
    echo 'cat /t/dhcp.conf > /etc/network.conf'
    echo 'sleep 25'
    snap 5
    echo 'netd status'
    echo 'echo ==DONE=='
    echo 'sleep 900'
} > "$D/s_flow.sh"
{
    echo 'echo ==START=='
    echo 'netd &'
    echo 'sleep 1'
    snap 0
    echo 'sleep 13'
    snap 1
    echo 'echo ==DONE=='
    echo 'sleep 900'
} > "$D/s_boot.sh"
{
    echo 'echo ==START=='
    echo 'netd &'
    echo 'sleep 14'
    snap 1
    echo 'echo ==SNAP2=='
    echo 'cat /etc/network.conf'
    echo 'echo ==END=='
    echo 'echo ==SNAP3=='
    echo 'cat /run/net.lease'
    echo 'echo ==END=='
    echo 'echo ==DONE=='
    echo 'sleep 900'
} > "$D/s_wlan.sh"
{
    echo 'echo ==START=='
    echo 'sleep 14'
    echo 'echo ==SNAP1=='
    echo 'cat /run/net.state'
    echo 'echo ==END=='
    echo 'echo ==DONE=='
    echo 'sleep 900'
} > "$D/s_none.sh"

build_image() {
    local name=$1 script=$2 conf=${3:-} wlan=${4:-} dhcp=yes
    local extra=()
    [ -n "$conf" ] && extra+=("/etc/network.conf=$conf")
    [ -n "$wlan" ] && extra+=("/etc/wlan.conf=$wlan")
    [ "${NO_DHCP:-}" = 1 ] && dhcp=no
    [ "$dhcp" = yes ] && extra+=("/bin/dhcp=$D/bin/dhcp.elf")
    bash tools/mkfsfi/mkfs.sh build "$D/d_$name.img" 8000 /bin/ /t/ /etc/ /proc/ /run/ \
        /bin/sh="$D/bin/sh.elf" /bin/sleep="$D/bin/sleep.elf" /bin/echo="$D/bin/echo.elf" \
        /bin/ping="$D/bin/ping.elf" /bin/cat="$D/bin/cat.elf" \
        /bin/netd="$D/bin/netd.elf" "/t/s.sh=$script" "/t/static.conf=$D/static.conf" \
        "/t/dhcp.conf=$D/dhcp.conf" "${extra[@]}" > "$D/mkfs_$name.txt" 2>&1 || { tail "$D/mkfs_$name.txt"; exit 1; }
}
build_image flow "$D/s_flow.sh"
build_image static "$D/s_boot.sh" "$D/legacy.conf"
build_image invalid "$D/s_boot.sh" "$D/broken.conf"
build_image wlan "$D/s_wlan.sh" "$D/wlan.conf"
NO_DHCP=1 build_image wlanpw "$D/s_wlan.sh" "$D/wlan.conf"
NO_DHCP=1 build_image wlansaved "$D/s_wlan.sh" "$D/wlan.conf" "$D/saved.wlan"
NO_DHCP=1 build_image wlanweak "$D/s_wlan.sh" "$D/wlan.conf" "$D/weak.wlan"
build_image control "$D/s_none.sh"

monitor() { printf '%s\n' "$2" | socat -t10 - "UNIX-CONNECT:$D/$1.mon" >/dev/null 2>&1; }
clean() { tr -cd '\11\12\15\40-\176' < "$D/$1.txt"; }
has() { clean "$1" | grep -aq "==$2=="; }

snapshot() {
    clean "$1" | awk -v want="==SNAP$2==" '$0 ~ want {on=1; next} /^==END==/ {on=0} on'
}
field() { snapshot "$1" "$2" | sed -n "s/^$3=//p" | tr -d '\r' | head -1; }
expect() {
    local n=$1 snap=$2 key=$3 want=$4 what=$5 got
    got=$(field "$n" "$snap" "$key")
    [ "$got" = "$want" ] && ok "$what ($key=$want)" || bad "$what ($key=$got, wanted $want)"
}

run_case() {
    local n=$1 limit=$2 flap=$3
    cp "$D/d_$n.img" "$D/disk-$n.img"
    : > "$D/$n.txt"
    timeout $((limit + 30)) qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$D/k.img" -m 512 \
        -append "osum nokbd nosched noproc nofs noring3 nethotwait nic script=sh /t/s.sh;exit" \
        -serial "file:$D/$n.txt" -display none -no-reboot \
        -drive "file=$D/disk-$n.img,format=raw,if=ide,index=0" \
        -netdev user,id=pn0 -device e1000,netdev=pn0,id=nic0,mac=52:54:00:aa:bb:01 \
        -monitor "unix:$D/$n.mon,server,nowait" >/dev/null 2>&1 &
    QPID=$!
    local t0 off=0 on=0
    t0=$(date +%s)
    while [ $(( $(date +%s) - t0 )) -lt "$limit" ]; do
        if [ "$flap" = 1 ] && [ $off -eq 0 ] && has "$n" LINKOFF; then monitor "$n" "set_link nic0 off"; off=1; fi
        if [ "$flap" = 1 ] && [ $on -eq 0 ] && has "$n" LINKON; then monitor "$n" "set_link nic0 on"; on=1; fi
        has "$n" DONE && break
        sleep 0.5
    done
    kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null; QPID=""
}

acks() { clean "$1" | grep -ac "dhcp: ack ip=$LEASE"; }

for c in $CASES; do
    case "$c" in
    flow)
        run_case flow 220 1
        has flow SNAP1 || bad "flow: script did not run"
        expect flow 1 state online "no config file boots with a lease"
        expect flow 0 conf missing "missing file is reported"
        expect flow 1 ip "$LEASE" "lease address"
        expect flow 1 mode dhcp "default mode"
        expect flow 2 state nolink "cable out"
        expect flow 3 state online "cable back: online again"
        expect flow 3 ip "$LEASE" "cable back: lease address"
        expect flow 4 state online "config edited at runtime: static applied"
        expect flow 4 mode static "runtime switch to static"
        expect flow 4 ip 10.0.2.99 "static address in use"
        expect flow 5 state online "switch back to dhcp"
        expect flow 5 mode dhcp "mode dhcp again"
        expect flow 5 ip "$LEASE" "lease after switching back"
        clean flow | grep -aq "^state=online" && ok "netd status prints the state file" || bad "netd status prints nothing"
        ;;
    static)
        run_case static 90 0
        expect static 1 state online "legacy fest file applied at boot"
        expect static 1 mode static "legacy modus=fest read"
        expect static 1 ip 10.0.2.77 "legacy address in use"
        [ "$(clean static | grep -ac 'dhcp: discover')" -eq 0 ] && ok "static mode never starts dhcp" || bad "static mode started dhcp"
        ;;
    invalid)
        run_case invalid 90 0
        expect invalid 0 conf invalid "broken file reported"
        expect invalid 1 state online "broken file falls back to dhcp"
        expect invalid 1 ip "$LEASE" "fallback lease address"
        ;;
    wlan)
        run_case wlan 90 0
        expect wlan 1 mode wlan "wlan mode read"
        expect wlan 1 state online "wlan mode keeps the client running"
        expect wlan 1 ip "$LEASE" "wlan mode lease address"
        snapshot wlan 2 | grep -aq '^mode=wlan' && ok "client leaves the mode in /etc/network.conf alone" || bad "client rewrote /etc/network.conf"
        snapshot wlan 2 | grep -aq '^ip=' && bad "lease keys leaked into /etc/network.conf" || ok "no lease keys in /etc/network.conf"
        snapshot wlan 3 | grep -aq "^ip=$LEASE" && ok "lease record in /run/net.lease" || bad "no lease record in /run/net.lease"
        ;;
    wlanpw)
        run_case wlanpw 60 0
        expect wlanpw 1 state failed "wlan mode without a saved network and without an address fails"
        expect wlanpw 1 reason wlan-needs-password "failure says the password is missing"
        ;;
    wlansaved)
        run_case wlansaved 60 0
        expect wlansaved 1 mode wlan "saved network: wlan mode read"
        [ "$(field wlansaved 1 reason)" != wlan-needs-password ] && ok "saved network is used without asking for a password" || bad "saved network still asks for a password"
        ;;
    wlanweak)
        run_case wlanweak 60 0
        expect wlanweak 1 reason wlan-needs-password "saved network with an unusable password asks again"
        ;;
    control)
        run_case control 60 0
        has control SNAP1 || bad "control: script did not run"
        [ "$(acks control)" -eq 0 ] && ok "control: no netd, no lease" || bad "control: lease without netd"
        [ -z "$(field control 1 state)" ] && ok "control: no state file without netd" || bad "control: state file exists"
        ;;
    *) bad "unknown case $c" ;;
    esac
done
echo "NETD: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
