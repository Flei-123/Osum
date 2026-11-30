#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
ROOT=$(pwd)
D=$(mktemp -d)
XPID=""
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
fin() { echo "VGS-GATE: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
LDREAL=$(readlink -f /lib/ld-musl-x86_64.so.1 2>/dev/null || echo /usr/lib/x86_64-linux-musl/libc.so)
QEMU=${QEMU_X86:-qemu-system-x86_64}
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
CPUS=${VGS_SMP:-4}
STRESS_CHECKS="vg_stress_resource vg_stress_paint_exact vg_stress_console_finished vg_stress_flips_finished"

if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.mb"; ok "kernel supplied"; else
    bash tools/build-kernel.sh "$D/k.mb" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
mkdir -p "$D/bin"
musl-gcc -static -O2 -o "$D/bin/t_virtgpu" tools/drm/t_virtgpu.c 2> "$D/cc.txt" && ok "test program builds" || { bad "test program"; head -5 "$D/cc.txt"; fin; }
. tools/unterbau/image.sh
build_image "$ROOT" "$D/img" && ok "image builds" || { bad "image"; fin; }

Xvfb -displayfd 3 -screen 0 800x600x24 -nolisten tcp 3>"$D/xdisplay" >/dev/null 2>&1 &
XPID=$!
i=0
while [ ! -s "$D/xdisplay" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
XD=":$(head -n1 "$D/xdisplay")"
[ "$XD" = ":" ] && { bad "Xvfb did not start"; fin; }

runvm() {
    local name=$1 kernel=$2 i=0 pid
    cp -f "$D/img/disk.img" "$D/$name.img"
    DISPLAY=$XD timeout 250 $QEMU "${KVM[@]}" -smp "$CPUS" -kernel "$kernel" -m 512 \
        -append "osum vfs gfx smpfrueh nokbd nosched noproc nofs script=/bin/t_virtgpu stress;exit" -serial "file:$D/$name.ser" \
        -display gtk,gl=on -vga none -device virtio-vga-gl -no-reboot -drive "file=$D/$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/$name.qemu" 2>&1 &
    pid=$!
    while [ $i -lt 960 ]; do
        grep -qa "VGT_DONE" "$D/$name.ser" 2>/dev/null && break
        kill -0 $pid 2>/dev/null || break
        sleep 0.25; i=$((i+1))
    done
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
    rm -f "$D/$name.img"
}
verdict() { grep -a "^T t_virtgpu\.$2 " "$D/$1.ser" | tail -1; }
all_pass() {
    local t line
    for t in $STRESS_CHECKS; do
        line=$(verdict "$1" "$t")
        case "$line" in *" PASS"*) ;; *) return 1 ;; esac
    done
    return 0
}

runvm lock "$D/k.mb"
for t in $STRESS_CHECKS; do
    line=$(verdict lock "$t")
    case "$line" in *" PASS"*) ok "$t" ;; *) bad "$t: ${line:-no line}" ;; esac
done
grep -qa "VGT_DONE" "$D/lock.ser" && ok "stress test ran to the end ($CPUS cores)" || bad "stress test did not finish"
grep -qa "EXCEPTION" "$D/lock.ser" && bad "kernel exception" || ok "no kernel exception"

if [ -n "${KERNEL_NOLOCK:-}" ]; then
    cp "$KERNEL_NOLOCK" "$D/nolock.mb"
    runvm nolock "$D/nolock.mb"
    if all_pass nolock; then
        echo "  INFO  kernel without the ring lock also passes: the race was not provoked in this run"
    else
        ok "counter-proof: kernel without the ring lock fails the stress test"
    fi
fi
fin
