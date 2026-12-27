#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# A slow disk is not a broken disk: the drive stops completing writes for a
# while, then carries on, and the file system must not notice.
#
#   bash tools/fsrobust/slowdisk.sh <kernel> <image with sh, echo, sleep, mkdir> <work dir>
#
# Prints "slow=<seconds the change took> aborted=<lines> done=<0|1> rc=<qemu exit>".
# SLOW_STALL=<seconds> sets the length of the stall (default 20, below the
# drivers' 30 s command timeout).
set -u
# TCG only: under KVM every status poll is a slow VM exit, so even a kernel that
# counts polls outlasts the stall and the test proves nothing.
export OSUM_ACCEL=tcg OSUM_ACCEL_STILL=1
. "$(dirname "$0")/../lib/qemu.sh"
KERNEL=${1:?kernel}
IMAGE=${2:?image}
WORK=${3:?work dir}
STALL=${SLOW_STALL:-20}
# the guest's mkdir starts this long after the marker
GRACE=5
LIVE="$WORK/slow.img"
SERIAL="$WORK/slow.txt"
MONITOR="$WORK/slow.sock"
rm -f "$MONITOR"
: > "$SERIAL"
cp --sparse=always "$IMAGE" "$LIVE"

# nogroup: every change commits on its own, while the guest waits for it.
timeout 600 $QEMU_X86 -kernel "$KERNEL" -m 512 \
    -append "osum vfs nokbd nogroup script=sleep 5;echo ==SLOW==;sleep $GRACE;mkdir /tmp/slow;echo ==DONE==;exit" \
    -serial "file:$SERIAL" -display none -no-reboot \
    -drive "file=$LIVE,format=raw,if=ide,index=0,cache=directsync,id=disk0" \
    -monitor "unix:$MONITOR,server,nowait" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
QEMU=$!

# the marker on a line of its own, not the echoed command line
seen() { tr -d '\000\r' < "$SERIAL" 2>/dev/null | grep -qa "^$1"; }
throttle_writes() { # bytes per second, 0 = unlimited
    echo "block_set_io_throttle disk0 0 0 $1 0 0 0" | socat -t10 - "UNIX-CONNECT:$MONITOR" >/dev/null 2>&1
}
wait_for() {
    local i=0
    while [ $i -lt 6000 ]; do
        seen "$1" && return 0
        kill -0 "$QEMU" 2>/dev/null || return 1
        sleep 0.1
        i=$((i + 1))
    done
    return 1
}

took=0
done_seen=0
if wait_for "==SLOW=="; then
    # one byte per second: the first write still passes, the next one hangs
    throttle_writes 1
    start=$(date +%s)
    sleep $((GRACE + STALL))
    throttle_writes 0
    wait_for "==DONE==" && done_seen=1
    took=$(($(date +%s) - start))
fi
wait "$QEMU"
rc=$?
echo "slow=$took aborted=$(tr -d '\000' < "$SERIAL" | grep -ca 'journal aborted') done=$done_seen rc=$rc"
