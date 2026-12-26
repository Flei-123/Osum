#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate gpuselect: the launchers choose GPU or software in one place (kernel/user/gpuenv.fi). Without an i915 render
# node nothing changes: LIBGL_ALWAYS_SOFTWARE=1 stays and Firefox keeps software WebRender, also with `mesa` installed.
#   KERNEL=<image>  reuse a kernel. Not covered: the hardware branch (needs i915 silicon, see t_gputri).
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin GPUSELECT
. tools/lib/tmpdir.sh
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
D=$(mktemp -d); XPID=""; osum_tmp_guard "" "$D"
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$D"; summary_guard' EXIT
fin() { summary_emit "$pass" "$fail" 11; [ "$fail" = 0 ]; exit; }

# Ratchet: a second place that picks a renderer is the old special case coming back.
owners() { grep -rlF --include='*.fi' -- "$2" "$1" | sed "s|^$1/||" | sort | tr '\n' ' '; }
ratchet() { # <user source dir>
    [ "$(owners "$1" LIBGL_ALWAYS_SOFTWARE)" = "gpuenv.fi " ] &&
    [ "$(owners "$1" gfx.webrender.software)" = "gpuenv.fi " ] &&
    [ "$(owners "$1" /dev/dri/renderD128)" = "drmnode.fi " ]
}
ratchet kernel/user && ok "one place for the renderer choice and the render node path" || bad "a second place picks a renderer"
cp -r kernel/user "$D/mutant" && printf '// LIBGL_ALWAYS_SOFTWARE=1\n' >> "$D/mutant/lxrun.fi"
ratchet "$D/mutant" && bad "counter-proof: the ratchet missed a second place" || ok "counter-proof: a second place is reported"

if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.img"; else
    bash tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.txt" 2>&1 || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
bash tools/sync/build.sh "$D/bin" 0 sh gpuprobe > "$D/bin.txt" 2>&1 && ok "gpuprobe builds" || { bad "programs"; head -8 "$D/bin.txt"; fin; }
printf '/bin/gpuprobe\n' > "$D/s.sh"
: > "$D/mesa.installed"
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 20000 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf" \
    "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ /usr/ /usr/share/ \
    /usr/share/lx/ "/usr/share/lx/mesa.installed=$D/mesa.installed" "/bin/gpuprobe=$D/bin/gpuprobe.elf" \
    "/bin/sh=$D/bin/sh.elf" /t/ "/t/s.sh=$D/s.sh" > "$D/mkfs.txt" 2>&1 || { bad "disk image"; tail -3 "$D/mkfs.txt"; fin; }
CPU=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU=(-cpu host)
boot() { # <serial log> <display args...>
    local log=$1
    shift
    cp "$D/d.img" "$D/run.img"
    timeout 120 $QEMU_X86 "${CPU[@]}" -smp 1 -kernel "$D/k.img" -m 512 "$@" -no-reboot \
        -append "osum vfs gfx nokbd nosched nofs script=sh /t/s.sh;exit" -serial "file:$log" \
        -drive "file=$D/run.img,format=raw,if=ide,index=0" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
}
software() { # <log> <machine>
    has "$1" "GPUPROBE hardware=no" "$2: no hardware GPU"
    has "$1" "GPUPROBE env=LIBGL_ALWAYS_SOFTWARE=1" "$2: Linux apps keep the software renderer"
    has "$1" "GPUPROBE prefs=0" "$2: Firefox prefs untouched"
}
boot "$D/plain.txt" -vga std -display none
grep -a "^GPUPROBE node=" "$D/plain.txt"
grep -qa "^GPUPROBE node=virtio_gpu" "$D/plain.txt" && bad "-vga std: the machine is not the plain one" || ok "-vga std: not a virtio_gpu render node"
software "$D/plain.txt" "plain VGA"

Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$D/xdisplay" >/dev/null 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$D/xdisplay" ] && break; sleep 0.1; done
DISPLAY=":$(head -n1 "$D/xdisplay")" boot "$D/virgl.txt" -vga none -device virtio-vga-gl -display gtk,gl=on
has "$D/virgl.txt" "GPUPROBE node=virtio_gpu" "virtio-vga-gl has a virtio_gpu render node"
software "$D/virgl.txt" "virtio-gpu render node"
fin
