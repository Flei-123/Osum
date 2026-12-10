#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin VGPUDISP
D=$(mktemp -d)
XPID=""
trap 'kill $XPID 2>/dev/null; rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
WORDS=${VGPUDISP_WORDS:-gfx disp wm wmdauer wmshell}

if [ -n "${VGPUDISP_KERNEL:-}" ]; then cp "$VGPUDISP_KERNEL" "$D/k.mb"; else
    bash tools/build-kernel.sh "$D/k.mb" --stufe 0 > "$D/build.txt" 2>&1 || { tail -5 "$D/build.txt"; bad "kernel build"; summary_emit "$pass" "$fail" 1; exit 1; }
fi

Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$D/xdisplay" >/dev/null 2>&1 &
XPID=$!
i=0; while [ ! -s "$D/xdisplay" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
XD=":$(head -n1 "$D/xdisplay")"
[ "$XD" = ":" ] && { bad "Xvfb did not start"; summary_emit "$pass" "$fail" 1; exit 1; }
ACC=(); [ -w /dev/kvm ] && ACC=(-accel kvm -cpu host)

boot() {
    local tag=$1 kernel=$2 display=$3 i=0 pid
    shift 3
    DISPLAY=$XD timeout 150 qemu-system-x86_64 "${ACC[@]}" -kernel "$kernel" -m 512 -append "$WORDS" \
        -serial "file:$D/$tag.ser" -display "$display" -no-reboot "$@" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/$tag.qemu" 2>&1 &
    pid=$!
    while [ $i -lt 400 ]; do
        grep -qaE "kernel: done|EXCEPTION" "$D/$tag.ser" 2>/dev/null && break
        kill -0 $pid 2>/dev/null || break
        sleep 0.2; i=$((i+1))
    done
    sleep 5
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$D/$tag.ser" > "$D/$tag.txt"
}
tiles_busy() { sed -n 's/^disp: tiles all=[0-9]*  frei=[0-9]*  belegt=\([0-9]*\).*/\1/p' "$D/$1.txt" | head -n1; }
survives() {
    local tag=$1 label=$2 busy
    grep -aq "^vgpu: bdf=" "$D/$tag.txt" && ok "$label: the virtio-gpu driver came up" || bad "$label: no virtio-gpu"
    grep -aq "EXCEPTION" "$D/$tag.txt" && bad "$label: kernel exception: $(grep -a -m1 -A8 EXCEPTION "$D/$tag.txt" | grep -a -m1 'vgpu\.\|rip=' | tr -s ' ')" || ok "$label: no kernel exception while the idle task polls the device"
    grep -aq "^kernel: done" "$D/$tag.txt" && ok "$label: the boot reaches the end" || bad "$label: the boot does not finish"
    busy=$(tiles_busy "$tag")
    [ "${busy:-0}" = 4 ] && ok "$label: the window keeps four tiles (APIC, IOAPIC, virtio-gpu, framebuffer), the EDID read gave nothing back that it did not take" || bad "$label: window tiles in use ${busy:-none}, expected 4"
}

echo "== virtio-vga-gl: disp probes the EDID in the BAR the virtio-gpu config shares"
boot gl "$D/k.mb" gtk,gl=on -vga none -device virtio-vga-gl
survives gl "virtio-vga-gl"
echo "== virtio-vga without GL"
boot flat "$D/k.mb" gtk -vga none -device virtio-vga
survives flat "virtio-vga"
echo "== control: plain std VGA, no virtio-gpu, the EDID mapping is still released"
boot std "$D/k.mb" gtk -vga std
grep -aq "EXCEPTION" "$D/std.txt" && bad "std: kernel exception" || ok "std: no kernel exception"
grep -aq "^disp: edid ok" "$D/std.txt" && ok "std: the EDID is still read from the card" || bad "std: EDID not read"
grep -aq "^vgpu: bdf=" "$D/std.txt" && bad "std: a virtio-gpu showed up" || ok "std: no virtio-gpu involved"

if [ -n "${VGPUDISP_PREV:-}" ]; then
    echo "== counter-proof: the kernel before the fix"
    boot prev "$VGPUDISP_PREV" gtk,gl=on -vga none -device virtio-vga-gl
    grep -aq "EXCEPTION 14" "$D/prev.txt" && grep -aq "vgpu.event_check" "$D/prev.txt" && ok "counter-proof: the old kernel faults in vgpu.event_check" || bad "counter-proof: the old kernel did not fault"
    [ "$(tiles_busy prev)" = 3 ] && ok "counter-proof: the old kernel lost the virtio-gpu tile (3 in use)" || bad "counter-proof: tile count $(tiles_busy prev)"
fi
summary_emit "$pass" "$fail" 11
