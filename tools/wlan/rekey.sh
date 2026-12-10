#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE="$PWD"
export FIRNLIB="$HERE/lib"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' present" || ok "$3"; }
command -v qemu-system-x86_64 >/dev/null || { echo "WLANREKEY: skipped, no qemu"; exit 0; }
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
. tools/lib/firnenv.sh
SNAPS=${WLANREKEY_SNAPS:-5}
SNAP_SEC=${WLANREKEY_SNAP_SEC:-6}
PINGS=${WLANREKEY_PINGS:-24}

mkdir -p "$T/blobs" "$T/bin"
python3 -I tools/iwlfh/ref.py gen "$T/blobs" || { bad "reference generator"; exit 1; }
FWPATH=/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode
bash tools/sync/build.sh "$T/bin" 0 sh echo cat sleep ping dhcp > "$T/b.txt" 2>&1 \
    && ok "programs build" || { bad "programs build"; tail "$T/b.txt"; echo "WLANREKEY: $pass ok, $fail fail"; exit 1; }
./tools/build-kernel.sh "$T/k.img" --stufe 0 --testbed > "$T/k.txt" 2>&1 \
    && ok "kernel builds" || { bad "kernel build"; tail -30 "$T/k.txt"; echo "WLANREKEY: $pass ok, $fail fail"; exit 1; }

{
    echo 'echo ==START=='
    i=0
    while [ "$i" -lt "$SNAPS" ]; do echo "sleep $SNAP_SEC"; i=$((i+1)); done
    echo 'dhcp'
    echo "ping -c $PINGS 192.168.77.1"
    echo 'echo ==PINGS=='
    echo 'ping -c 3 192.168.77.1'
    echo 'echo ==AFTER=='
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$T/s.sh"
printf 'ssid OrientFake\npsk orient-fake-pw1\n' > "$T/good.conf"
bash tools/mkfsfi/mkfs.sh build "$T/r.img" 20000 --v3 /bin/ /t/ /etc/ /proc/ /lib/ /lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ \
    /bin/sh="$T/bin/sh.elf" /bin/echo="$T/bin/echo.elf" /bin/cat="$T/bin/cat.elf" /bin/sleep="$T/bin/sleep.elf" /bin/ping="$T/bin/ping.elf" /bin/dhcp="$T/bin/dhcp.elf" \
    "/t/s.sh=$T/s.sh" "$FWPATH=$T/blobs/v7.bin" "/etc/wlan.conf=$T/good.conf" > "$T/r.mkfs" 2>&1 \
    || { tail -3 "$T/r.mkfs"; bad "image"; exit 1; }

run() {
    local n=$1 words=$2
    timeout ${WLANREKEY_TIMEOUT:-400} qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$T/k.img" -m 512 \
        -append "osum vfs $words script=sh /t/s.sh;exit" \
        -serial "file:$T/$n.txt" -display none -no-reboot -nic none \
        -drive "file=$T/r.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$T/$n.txt" > "$T/$n.klar"
    [ -z "${WLANREKEY_KEEP:-}" ] || cp "$T/$n.klar" "$WLANREKEY_KEEP.$n.klar"
}
section() { awk -v a="$2" -v b="$3" '$0 ~ a {f=1} $0 ~ b {f=0} f' "$1"; }

echo "-- A: AP rekeys the group key after traffic started; the station answers"
run a "iwlfhtest iwlfhbind nic fakerekey"
A="$T/a.klar"
has "$A" 'fakeap: m4 ok' "joined"
has "$A" 'fakeap: rekey m1' "AP sent group message 1"
has "$A" 'fakeap: rekey ok' "AP verified group message 2 (MIC)"
hasnot "$A" 'fakeap: rekey lost' "AP never gave up on the station"
section "$A" '==PINGS==' '==AFTER==' > "$T/a.after"
has "$T/a.after" 'octets from 192.168.77.1' "ping still works after the rekey"
section "$A" '==AFTER==' '==END==' > "$T/a.proc"
has "$T/a.proc" ' rekey=1 rekeybad=0' "/proc/wlan counts one accepted rekey"
has "$A" '==END==' "system keeps running"

echo "-- B: counter-proof wlnorekey (old behaviour): AP drops the unanswered station"
run b "iwlfhtest iwlfhbind nic fakerekey wlnorekey"
B="$T/b.klar"
has "$B" 'fakeap: rekey m1' "AP sent group message 1"
hasnot "$B" 'fakeap: rekey ok' "no answer without the handler"
has "$B" 'fakeap: rekey lost' "AP gave up on the station"
section "$B" '==AFTER==' '==END==' > "$T/b.after"
hasnot "$T/b.after" 'octets from 192.168.77.1' "ping dead after the lost rekey"

echo "WLANREKEY: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
