#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# The M5/M6 measurement program (t_i915.c): run against the host stand-in (t_i915_fake.c) with counter-proofs, built
# static for the device, and refused cleanly on a QEMU machine without i915.
#   KERNEL=<image>  reuse a kernel; I915_OUT=<dir>  keep the static device binary (what goes to the HP).
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin I915PROBE-GATE
. tools/lib/tmpdir.sh
. compat/linuxkpi/drmobjs.sh
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
fin() { summary_emit "$pass" "$fail" 17; exit $?; }

tree=$(lkpi_drm_tree "$D" 2> "$D/fetch.txt") || { bad "fetch the pinned uapi headers"; tail -3 "$D/fetch.txt"; fin; }
# The tree's uapi headers are not "headers_install"ed: the kernel-only annotations are defined away here.
CFLAGS=(-O2 -Wall -Wextra -Werror -Wno-unused-function -D__user= "-D__packed=__attribute__((packed))"
    -I "$tree/include/uapi/drm")

echo "== host stand-in"
gcc "${CFLAGS[@]}" -o "$D/host" tools/drm/t_i915.c tools/drm/t_i915_fake.c -Wl,--wrap=open,--wrap=ioctl,--wrap=mmap \
    2> "$D/cc.txt" && ok "host build" || { bad "host build"; head -8 "$D/cc.txt"; fin; }
# case <name> <fault> <expected exit> <line>...
probe() {
    local name=$1 injected=$2 want=$3 rc line
    shift 3
    T_I915_FAULT="$injected" "$D/host" 0x5916 > "$D/$name.txt" 2>&1; rc=$?
    [ $rc -eq "$want" ] && ok "$name: exit $rc" || bad "$name: exit $rc, expected $want"
    for line in "$@"; do has "$D/$name.txt" "$line" "$name: $line"; done
}
probe healthy "" 0 "T t_i915.chipset_id PASS 0x5916" "T t_i915.store PASS 100/100" "T t_i915.m5 PASS" "T t_i915.m6 PASS"
probe wrong-chip chipset 1 "T t_i915.chipset_id FAIL 0x1234" "T t_i915.m5 FAIL" "T t_i915.m6 PASS"
probe hang hang 1 "T t_i915.store FAIL 0/100" "T t_i915.resets FAIL reset_count=1" "T t_i915.m6 FAIL"

echo "== device build"
musl-gcc -static "${CFLAGS[@]}" -idirafter /usr/include -idirafter /usr/include/x86_64-linux-gnu \
    -o "$D/t_i915" tools/drm/t_i915.c 2> "$D/musl.txt" && ok "static device binary" \
    || { bad "static build"; head -8 "$D/musl.txt"; fin; }
[ -z "${I915_OUT:-}" ] || { mkdir -p "$I915_OUT" && cp "$D/t_i915" "$I915_OUT/t_i915" && ok "binary kept in $I915_OUT"; }

echo "== QEMU without i915"
if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.img"; else
    bash tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.txt" 2>&1 || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
bash tools/sync/build.sh "$D/bin" 0 sh > "$D/sh.txt" 2>&1 || { bad "shell"; head -5 "$D/sh.txt"; fin; }
printf '/bin/t_i915 0x5916\n' > "$D/s.sh"
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 20000 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf" \
    "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ "/bin/t_i915=$D/t_i915" \
    "/bin/sh=$D/bin/sh.elf" /t/ "/t/s.sh=$D/s.sh" > "$D/mkfs.txt" 2>&1 || { bad "disk image"; tail -3 "$D/mkfs.txt"; fin; }
CPU=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU=(-cpu host)
timeout 120 $QEMU_X86 "${CPU[@]}" -smp 1 -kernel "$D/k.img" -m 512 -vga std -display none \
    -no-reboot -append "osum vfs gfx nokbd nosched nofs script=sh /t/s.sh;exit" -serial "file:$D/q.txt" \
    -drive "file=$D/d.img,format=raw,if=ide,index=0" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
has "$D/q.txt" "T t_i915.device FAIL no i915 device" "qemu: refused without i915"
grep -qa "EXCEPTION" "$D/q.txt" && bad "qemu: kernel exception" || ok "qemu: no kernel exception"
fin
