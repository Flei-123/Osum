#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fsstall/run.sh -- the system must stay responsive while files are written.
#
# Four cores, a throttled AHCI disk, several processes writing and fsyncing
# large files. Meanwhile a heartbeat that never touches the file system, a
# directory listing and an exec are timed (kernel/user/fsstall.fi).
#
# usage: bash tools/fsstall/run.sh        (run it through /root/jarvis/bin/heavy)
#        KERNEL=<k.mb> measures an already built kernel; SECS, WRITERS, IOPS,
#        BPS shape the load.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
export FIRNLIB="$PWD/lib"
SECS=${SECS:-20}
WRITERS=${WRITERS:-3}
FILE_MIB=${FILE_MIB:-8}
IOPS=${IOPS:-200}
BPS=${BPS:-4194304}
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT

if [ -n "${KERNEL:-}" ]; then
    cp "$KERNEL" "$D/k.mb"
else
    bash tools/build-kernel.sh "$D/k.mb" --stufe 0 > "$D/k.log" 2>&1 || { echo "FSSTALL: kernel build failed"; tail -8 "$D/k.log"; exit 1; }
fi
as --64 -o "$D/crt.o" kernel/user/crt.s
for p in sh cat fsstall; do
    "$FIRNC" "kernel/user/$p.fi" -o "$D/$p.o" && ld -T kernel/user/user.ld \
        --defsym=USER_ENTRY=_F0.u_start -o "$D/$p.elf" "$D/crt.o" "$D/$p.o" \
        || { echo "FSSTALL: building $p failed"; exit 1; }
done
mkdir -p "$D/etc"
SPECS=()
for i in $(seq 1 100); do
    echo "entry $i" > "$D/etc/f$i.conf"
    SPECS+=("/etc/f$i.conf=$D/etc/f$i.conf")
done
bash tools/mkfsfi/mkfs.sh build "$D/root.img" 524288 --v3 --inodes=1024 --journal /bin/ /etc/ /load/ /proc/ \
    "/bin/sh=$D/sh.elf" "/bin/cat=$D/cat.elf" "/bin/fsstall=$D/fsstall.elf" "${SPECS[@]}" \
    > "$D/mkfs.log" 2>&1 || { echo "FSSTALL: mkfs failed"; tail -5 "$D/mkfs.log"; exit 1; }

CMD="osum vfs nokbd nosched noproc nofs noring3 script=fsstall run $SECS $WRITERS $FILE_MIB;cat /proc/vfscache;exit"
timeout $((SECS * 4 + 180)) $QEMU_X86 -machine q35 -cpu max -m 512 -smp 4 -kernel "$D/k.mb" -append "$CMD" \
    -display none -no-reboot -serial "file:$D/serial.txt" \
    -drive "file=$D/root.img,format=raw,if=none,id=d0,throttling.iops-total=$IOPS,throttling.bps-total=$BPS" \
    -device ahci,id=a0 -device ide-hd,drive=d0,bus=a0.0 \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
rc=$?
sed -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' -e 's/\r//g' "$D/serial.txt" > "$D/serial.clean"
echo "qemu rc=$rc"
grep -a "^fsstall:\|^fslock\.\|lock: stuck\|panic" "$D/serial.clean"
[ -n "${KEEP_LOG:-}" ] && cp "$D/serial.clean" "$KEEP_LOG"
