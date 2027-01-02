#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Write order at the block device: no commit record before its data is flushed.
# A kill test cannot show this (the host keeps every write of a killed QEMU), so
# every request is logged with QEMU's blklogwrites and checked afterwards.
# Usage: order.sh <journal image> <work dir> <run number>   (kernel: FSR_KERNEL)
# FSR_TX_MAX also bounds the size of every journal transaction.
set -u
OSUM_ACCEL_STILL=${OSUM_ACCEL_STILL:-0} . "$(dirname "${BASH_SOURCE[0]}")/../lib/qemu.sh"   # $QEMU_X86
cd "$(dirname "$0")/../.."

IMAGE=$1
DIR=$2
NR=$3
K=${FSR_KERNEL:?FSR_KERNEL is not set}
SECONDS_OF_WORK=${FSR_ORDER_S:-4}
LIVE="$DIR/r-live-$NR.img"
LOG="$DIR/r-log-$NR.bin"
SER="$DIR/r-ser-$NR.txt"
cp --sparse=always "$IMAGE" "$LIVE"
: > "$LOG"
rm -f "$SER"

# Same split as ordered.sh: write-through on even runs, write-behind on odd ones.
WORDS=""
[ $((NR % 2)) = 0 ] && WORDS="nowblazy"

$QEMU_X86 -kernel "$K" -m 512 -display none -no-reboot \
    -blockdev "driver=file,filename=$LIVE,node-name=disk" \
    -blockdev "driver=file,filename=$LOG,node-name=log" \
    -blockdev "driver=blklogwrites,file=disk,log=log,node-name=traced" \
    -device "ide-hd,drive=traced,bus=ide.0,write-cache=on" \
    -device "isa-debug-exit,iobase=0xf4,iosize=0x04" \
    -append "osum vfs nokbd $WORDS script=fsrord" -serial "file:$SER" > "$DIR/r-qemu-$NR.txt" 2>&1 &
QPID=$!
started=0
for _ in $(seq 1 2400); do
    if tr -d '\000' 2>/dev/null < "$SER" | grep -qa 'fsrord: los'; then
        started=1
        break
    fi
    kill -0 "$QPID" 2>/dev/null || break
    sleep 0.05
done
[ "$started" = 1 ] && sleep "$SECONDS_OF_WORK"
kill "$QPID" 2>/dev/null
wait "$QPID" 2>/dev/null

python3 tools/fsrobust/order_check.py "$LIVE" "$LOG" ${FSR_TX_MAX:-} > "$DIR/r-c-$NR.txt" 2>&1
RC=$?
echo "run=$NR words=${WORDS:-lazy} started=$started check=$RC $(tail -1 "$DIR/r-c-$NR.txt")"
[ "$RC" = 0 ] || sed 's/^/    /' "$DIR/r-c-$NR.txt"
rm -f "$LIVE" "$LOG"
