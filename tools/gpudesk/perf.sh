#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Boots a kernel and runs kernel/user/deskperf.fi in the guest: the measuring program reads both counters and reports.
# The numbers of a QEMU guest without a desktop mean nothing; on a device run `deskperf` itself.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
PROGS="deskperf sh echo"
die() { echo "FAIL $1"; tail -15 "$2"; exit 1; }
bash tools/build-kernel.sh "$D/k0.mb" > "$D/k0.log" 2>&1 || die "the kernel does not build" "$D/k0.log"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/bin.log" 2>&1 || die "programs do not build" "$D/bin.log"
MK=""
for p in $PROGS; do MK="$MK /bin/$p=$D/bin/$p.elf"; done
bash tools/mkfsfi/mkfs.sh build "$D/root.img" 4096 /bin/ /dev/ /mnt/ $MK > "$D/mkfs.log" 2>&1 || die "mkfs" "$D/mkfs.log"
timeout 120 qemu-system-x86_64 -accel kvm -kernel "$D/k0.mb" -m 512 -smp 4 \
    -append "osum nokbd vfs nopart script=deskperf seconds=3;exit" \
    -serial "file:$D/serial.txt" -display none -no-reboot \
    -drive "file=$D/root.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
grep -a '^deskperf:' "$D/serial.txt"
grep -aqE '^deskperf: seconds=3 kernel_frames=[0-9]+ compositor_frames=0 cpu_busy_percent=([0-9]|[1-4][0-9]) ' "$D/serial.txt" \
    && echo "OK   deskperf reports on an idle system" || die "no plausible report" "$D/serial.txt"
