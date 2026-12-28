#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# One power failure against the ordered-data promises.
# Usage: ordered.sh <journal image> <work dir> <run number>   (kernel: FSR_KERNEL)
set -u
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

boot() { # script-and-words serial-file
    timeout 900 qemu-system-x86_64 -accel tcg -kernel "$K" -m 512 -append "osum vfs nokbd $1" \
        -serial "file:$2" -display none -no-reboot \
        -drive "file=$LIVE,format=raw,if=ide,index=0,cache=directsync" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
}

boot "script=fsrord" "$S1" &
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
pkill -9 -P "$QPID" 2>/dev/null
kill -9 "$QPID" 2>/dev/null
wait "$QPID" 2>/dev/null

# The second boot replays the journal; the host then reads the image.
boot "script=fsck /dev/hda;exit" "$S2"

SYNCED=$(tr -d '\000' < "$S1" | grep -a '^fsrord: dur=[0-9]*' | tail -1 | tr -dc '0-9')
FSCK=$(tr -d '\000' < "$S2" | grep -a '^fsck: errors = ' | head -1 | sed 's/.* = //')
python3 tools/fsrobust/ordered_check.py "$LIVE" "${SYNCED:-0}" > "$DIR/o-c-$NR.txt" 2>&1
RC=$?
echo "run=$NR ms=$MS started=$started synced=${SYNCED:-0} fsck=${FSCK:-?} check=$RC"
[ "$RC" = 0 ] || sed 's/^/    /' "$DIR/o-c-$NR.txt"
rm -f "$LIVE"
