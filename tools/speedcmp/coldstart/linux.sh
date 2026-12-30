#!/usr/bin/env bash
# One Linux boot: the same Firefox root as OrientOS, on the same kind of disk.
# usage: linux.sh <work> <outdir>
#   <work>/linux.ext4 is built once from the Firefox root (linux-image.sh).
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${1:?work directory}
OUT=${2:?output directory}
BASE=${LINUX_DIR:-/root/abbilder/svl/lin}
mkdir -p "$OUT"
: > "$OUT/ser.txt"
rm -f "$OUT/qmp.sock"
python3 -I "$HERE/watch.py" "$OUT/qmp.sock" "$OUT/ser.txt" d0 "$OUT/disk.json" &
WATCH=$!
timeout "${TMO:-900}" qemu-system-x86_64 -accel kvm -cpu host -smp "${SMP:-4}" -m "${MEM:-3072}" \
    -kernel "$BASE/vmlinuz" -initrd "$BASE/initrd" \
    -append "root=UUID=$(cat "$BASE/debuuid.txt") rw rootfstype=ext4 console=ttyS0 quiet panic=1 init=/usr/bin/linit fxs=cold fxl=fxroot" \
    -device ich9-ahci,id=ahci0 -drive "file=$BASE/debroot.ext4,format=raw,if=none,id=sys,snapshot=on" -device ide-hd,drive=sys,bus=ahci0.0 \
    -drive "file=$WORK/linux.ext4,format=raw,if=none,id=d0,snapshot=on${DRIVE_OPTS:-}" -device nvme,drive=d0,serial=fxnvme \
    -display none -no-reboot -serial "file:$OUT/ser.txt" -monitor none -qmp "unix:$OUT/qmp.sock,server,nowait" \
    > "$OUT/qemu.txt" 2>&1 &
QEMU=$!
while kill -0 "$QEMU" 2>/dev/null; do
    grep -aq FX-END "$OUT/ser.txt" && break
    sleep 1
done
kill "$QEMU" "$WATCH" 2>/dev/null
wait "$QEMU" "$WATCH" 2>/dev/null
