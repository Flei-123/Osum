#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/hwnet/build.sh -- kernel image + disk image for round HWNET.
#
#   tools/hwnet/build.sh <workdir> [stage]
#
# stage 0 = firnc0 (the Rust compiler), 1 = firnc1 (the one written in
# Firn). Both have to build the same thing; ./test.sh measures that, and
# this file exists so that the round's runner does not have to repeat
# the twenty lines.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
W=${1:?workdir}
S=${2:-0}
mkdir -p "$W"

export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh
. tools/lib/kernellink.sh
firnenv_need_firnc1
FC1=$FIRNC1
LDSCRIPT=kernel/kernel.ld
ULD=kernel/user/user.ld
PROGS=${HWNET_PROGS:-"sh ls cat echo ping wget dhcp"}
BLOCKS=${HWNET_BLOCKS:-8192}

if [ "$S" = 0 ]; then CC="$FIRNC"; else CC="$FC1"; fi

for f in boot isr switch smp hv; do
    as --64 -o "$W/$f.o" "kernel/arch/x86_64/$f.s" || exit 1
done
as --64 -o "$W/crt.o" kernel/user/crt.s || exit 1

"$CC" kernel/kmain.fi -o "$W/k.o" > "$W/build.log" 2>&1 || {
    echo "kmain.fi does not compile"; head -20 "$W/build.log"; exit 1; }
"$CC" kernel/uprog.fi -o "$W/u.o" >> "$W/build.log" 2>&1 || {
    echo "uprog.fi does not compile"; tail -20 "$W/build.log"; exit 1; }
kernel_link "$LDSCRIPT" "_F$S." "$W/k.elf" "$W" \
    "$W/k.o" "$W/u.o" 2>"$W/ld.err" || {
    echo "ld failed"; head -10 "$W/ld.err"; exit 1; }
objcopy -O elf32-i386 "$W/k.elf" "$W/k.mb" || exit 1

SPEC="/bin/"
. tools/lib/userprog.sh
for p in $PROGS; do
    up_build "$CC" "$p" "$W/$p.o" "$W/$p.elf" "$W/crt.o" "$ULD" "$S" \
        "$W/$p.err" || {
        echo "$p.fi does not compile"; tail -10 "$W/$p.err"; exit 1; }
    SPEC="$SPEC /bin/$p=$W/$p.elf"
done
bash tools/mkfsfi/mkfs.sh build "$W/disk.img" $BLOCKS $SPEC > "$W/mkfs.txt" 2>&1 \
    || { echo "mkfs failed"; tail -5 "$W/mkfs.txt"; exit 1; }
echo "hwnet/build: $W/k.mb + $W/disk.img (stage $S, $(echo $PROGS | wc -w) programs)"
