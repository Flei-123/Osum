#!/usr/bin/env bash
# One OrientOS boot of the Firefox root on an NVMe disk.
# usage: osum.sh <work> <kernel> <outdir>   (<work>/osum.img is built by the first call)
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${1:?work directory}
KERNEL=${2:?kernel image}
OUT=${3:?output directory}
mkdir -p "$OUT"
: > "$OUT/ser.txt"
rm -f "$OUT/qmp.sock"
python3 -I "$HERE/watch.py" "$OUT/qmp.sock" "$OUT/ser.txt" d0 "$OUT/disk.json" &
WATCH=$!
KERNEL=$KERNEL DISK=$WORK/osum.img DRIVE=nvme DRIVE_SNAP=1 SMP=${SMP:-4} BLOCKS=${BLOCKS:-2000000} TMO=${TMO:-900} \
    KARGS="osum vfs nokbd nosched noproc nofs gfx" \
    QEMU_EXTRA="-qmp unix:$OUT/qmp.sock,server,nowait ${QEMU_MORE:-}" \
    bash "$HERE/../../linuxapps/run.sh" "${FXWD:?Firefox workdir}" "$HERE/guest.sh" "$OUT" > "$OUT/run.log" 2>&1
kill "$WATCH" 2>/dev/null
wait "$WATCH" 2>/dev/null
