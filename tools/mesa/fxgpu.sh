#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${MESA_PROBE_WD:-/root/fxhp}
PKG=${MESA_PKG:-$WD/mesa-virgl-26.1.6}
OUT=${1:?output directory}
KERNEL=${KERNEL:?kernel image (osum.mb)}
T=$(mktemp -d)
XPID=""
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$OUT"
Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$T/xdisplay" >/dev/null 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$T/xdisplay" ] && break; sleep 0.1; done
export DISPLAY=":$(head -n1 "$T/xdisplay")"
EXTRA="$(python3 -I tools/mesa/extra.py "$PKG" "$WD/fxrun/spec.txt") /etc/fxg.sh=$PWD/tools/mesa/guest-fxgpu-client.sh@755 /etc/fx3.sh=$PWD/tools/mesa/guest-fxgpu-client.sh@755"
env GUI=1 DONE=FX-END MEM=${MEM:-3072} BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-700} DISPLAY="$DISPLAY" KERNEL="$KERNEL" EXTRA="$EXTRA" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace script=sh /etc/fx.sh;exit" \
    QEMU_EXTRA="-vga none -device virtio-vga-gl -display gtk,gl=on" \
    /root/jarvis/bin/heavy bash tools/linuxapps/run.sh "$WD" tools/mesa/guest-fxgpu.sh "$OUT" > "$OUT/run.log" 2>&1
S=$OUT/ser.clean
echo "FXGPU dmabuf commits seen by wayd: $(grep -ac 'wayd-trace dmpx' "$S")"
grep -a '^FXGL' "$S" | head -3
grep -a 'libEGL debug: using driver' "$S" | sort | uniq -c | head -3
sed -n '/^FXGPU moz/,/^FXGPU log/p' "$S" | head -40 | cut -c1-200
