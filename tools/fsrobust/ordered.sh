#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# One power failure against the ordered-data promises.
# Usage: ordered.sh <journal image> <work dir> <run number>   (kernel: FSR_KERNEL)
set -u
OSUM_ACCEL_STILL=${OSUM_ACCEL_STILL:-0} . "$(dirname "${BASH_SOURCE[0]}")/../lib/qemu.sh"   # $QEMU_X86
cd "$(dirname "$0")/../.."

IMAGE=$1
DIR=$2
NR=$3
K=${FSR_KERNEL:?FSR_KERNEL is not set}
MINMS=${FSR_MINMS:-120}
SPANMS=${FSR_SPANMS:-6000}
LIVE="$DIR/o-live-$NR.img"
S1="$DIR/o-w-$NR.txt"
S2="$DIR/o-v-$NR.txt"
rm -f "$S1" "$S2"
cp --sparse=always "$IMAGE" "$LIVE"

QEMU=($QEMU_X86 -kernel "$K" -m 512 -display none -no-reboot
    -drive "file=$LIVE,format=raw,if=ide,index=0,cache=directsync"
    -device "isa-debug-exit,iobase=0xf4,iosize=0x04")

# Even runs write every block through at once (nowblazy): data then sits on the
# disk long before its commit, which is what a reused block would give away.
# Odd runs keep it in the write-behind table, where only the commit order saves it.
WORDS=""
[ $((NR % 2)) = 0 ] && WORDS="nowblazy"

# No wrapper around this one: $! must be QEMU itself, or the kill misses it.
"${QEMU[@]}" -append "osum vfs nokbd $WORDS script=fsrord" -serial "file:$S1" >/dev/null 2>&1 &
QPID=$!
started=0
for _ in $(seq 1 2400); do
    if tr -d '\000' 2>/dev/null < "$S1" | grep -qa 'fsrord: los'; then
        started=1
        break
    fi
    kill -0 "$QPID" 2>/dev/null || break
    sleep 0.05
done
MS=$(( MINMS + (RANDOM * 32768 + RANDOM) % SPANMS ))
[ "$started" = 1 ] && sleep "$(awk "BEGIN{printf \"%.3f\", $MS/1000}")"
kill -9 "$QPID" 2>/dev/null
wait "$QPID" 2>/dev/null

# The second boot replays the journal; the host then reads the image.
timeout 900 "${QEMU[@]}" -append "osum vfs nokbd script=fsck /dev/hda;exit" -serial "file:$S2" >/dev/null 2>&1

SYNCED=$(tr -d '\000' < "$S1" | grep -a '^fsrord: dur=[0-9]*' | tail -1 | tr -dc '0-9')
FSCK=$(tr -d '\000' < "$S2" | grep -a '^fsck: errors = ' | head -1 | sed 's/.* = //')
python3 tools/fsrobust/ordered_check.py "$LIVE" "${SYNCED:-0}" > "$DIR/o-c-$NR.txt" 2>&1
RC=$?
echo "run=$NR words=${WORDS:-lazy} ms=$MS started=$started synced=${SYNCED:-0} fsck=${FSCK:-?} check=$RC"
[ "$RC" = 0 ] || sed 's/^/    /' "$DIR/o-c-$NR.txt"
[ "${FSCK:-?}" = 0 ] || tr -d '\000' < "$S2" | tail -12 | sed 's/^/    /'
[ "$RC" != 0 ] || rm -f "$LIVE"
