#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate gputrivirgl: the OpenGL path of t_gputri from the Mesa package, in the Osum guest on virtio-vga-gl.
#   tools/mesa/gputri/virgl.sh <out dir>   MESA_PKG=<package dir>  KERNEL=<image>  MESA_PROBE_WD=<firefox root>
# virgl on a host without a GPU renders with llvmpipe, so strict mode must refuse it.
set -uo pipefail
cd "$(dirname "$0")/../../.."
. tools/lib/summary.sh; summary_begin GPUTRIVIRGL
WD=${MESA_PROBE_WD:-/root/fxhp}
PKG=${MESA_PKG:-$WD/mesa-26.1.6}
OUT=${1:?output directory}
T=$(mktemp -d)
XPID=""
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$T"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
[ -f "$PKG/files.tsv" ] || { bad "no Mesa package at $PKG (tools/mesa/build.sh)"; summary_emit 0 1 1; exit 1; }
mkdir -p "$OUT"
if [ -z "${KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$T/k.mb" --stufe 0 > "$T/build.txt" 2>&1 || { tail -5 "$T/build.txt"; summary_emit 0 1 1; exit 1; }
    KERNEL=$T/k.mb
fi
EXTRA=$(python3 -I tools/mesa/extra.py "$PKG" "$WD/fxrun/spec.txt")
Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$T/xdisplay" >/dev/null 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$T/xdisplay" ] && break; sleep 0.1; done
export DISPLAY=":$(head -n1 "$T/xdisplay")"
env GUI=1 DISPLAY="$DISPLAY" KERNEL="$KERNEL" EXTRA="$EXTRA" TMO=${TMO:-420} \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace script=sh /etc/fx.sh;exit" \
    QEMU_EXTRA="-vga none -device virtio-vga-gl -display gtk,gl=on" \
    bash tools/linuxapps/run.sh "$WD" tools/mesa/gputri/guest-virgl.sh "$OUT" > "$OUT/run.log" 2>&1
S=$OUT/ser.clean
[ -s "$S" ] || { bad "no serial output"; tail -5 "$OUT/run.log"; summary_emit "$pass" "$fail" 1; exit 1; }
grep -a 'gputri\.\|^GPUTRI' "$S"
has() { grep -qaE -- "$1" "$S" && ok "$2" || bad "$2"; }
has 'gputri.gl_renderer PASS virgl' "Mesa picked virgl on the virtio-gpu render node without being told"
has '^GPUTRI strict rc=3' "a software host behind virgl is refused"
has '^GPUTRI software rc=0' "triangle rendered into a dma-buf matches the CPU reference"
has 'gputri.gl_samples PASS 100/100' "100 of 100 samples within 2 per channel"
has '^GPUTRI injected rc=1' "counter-proof: an injected colour error fails the comparison"
summary_emit "$pass" "$fail" 5
[ "$fail" = 0 ]
