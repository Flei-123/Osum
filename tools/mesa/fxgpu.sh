#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin FXGPU
WD=${MESA_PROBE_WD:-/root/fxhp}
PKG=${MESA_PKG:-$WD/mesa-26.1.6}
OUT=${1:?output directory}
T=$(mktemp -d)
XPID=""
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$T"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
mkdir -p "$OUT"
if [ -z "${KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$T/k.mb" --stufe 0 > "$T/build.txt" 2>&1 || { tail -5 "$T/build.txt"; summary_emit 0 1 1; exit 1; }
    KERNEL=$T/k.mb
fi
BOOT=tools/mesa/guest-fxgpu.sh
CLIENT=tools/mesa/guest-fxgpu-client.sh
EXPECT_LM=WebRender
if [ -n "${FXGPU_SOFTWARE:-}" ]; then
    sed 's/ t d &/ t \&/' "$BOOT" > "$T/boot.sh"
    sed -e 's/"gfx.webrender.all", true/"gfx.webrender.all", false/' -e 's/"gfx.webrender.software", false/"gfx.webrender.software", true/' "$CLIENT" > "$T/client.sh"
    BOOT=$T/boot.sh
    CLIENT=$T/client.sh
    EXPECT_LM="WebRender (Software)"
fi
Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$T/xdisplay" >/dev/null 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$T/xdisplay" ] && break; sleep 0.1; done
export DISPLAY=":$(head -n1 "$T/xdisplay")"
EXTRA="$(python3 -I tools/mesa/extra.py "$PKG" "$WD/fxrun/spec.txt") /etc/fxg.sh=$(realpath "$CLIENT")@755 /etc/fx3.sh=$(realpath "$CLIENT")@755 /usr/lib/firefox/defaults/pref/autoconfig.js=$PWD/tools/mesa/fxgpu-autoconfig.js@644 /usr/lib/firefox/fxgpu.cfg=$PWD/tools/mesa/fxgpu.cfg@644"
env GUI=1 DONE=FX-END MEM=${MEM:-3072} BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-700} DISPLAY="$DISPLAY" KERNEL="$KERNEL" EXTRA="$EXTRA" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace script=sh /etc/fx.sh;exit" \
    QEMU_EXTRA="-vga none -device virtio-vga-gl -display gtk,gl=on" \
    /root/jarvis/bin/heavy bash tools/linuxapps/run.sh "$WD" "$BOOT" "$OUT" > "$OUT/run.log" 2>&1
S=$OUT/ser.clean
[ -s "$S" ] || { bad "no serial output"; summary_emit "$pass" "$fail" 1; exit 1; }
grep -aq 'vgpu: control ring used without' "$S" && bad "a control ring sender skipped the vgpu lock"
grep -aq 'vgpu: resize failed' "$S" && bad "the virtio-gpu driver switched itself off during a resize"
lm=$(sed -n 's/^FXLM //p' "$S" | head -n1)
[ "$lm" = "$EXPECT_LM" ] && ok "Firefox layer manager is '$lm'" || bad "Firefox layer manager is '$lm', expected '$EXPECT_LM'"
grep -aq '^FXHARDWARE no' "$S" && ok "a host without GPU is reported as no hardware" || bad "FXHARDWARE does not say no: $(sed -n 's/^FXHARDWARE //p' "$S" | head -n1)"
commits=$(grep -ac 'wayd-trace dmpx' "$S")
if [ -z "${FXGPU_SOFTWARE:-}" ]; then
    grep -aq '^FXFEATURES .*"hwCompositing":{"status":"force_enabled"}.*"webrender":{"status":"force_enabled"}' "$S" && ok "hardware compositing and WebRender are enabled" || bad "feature report lacks hardware WebRender"
    grep -aq '^FXGL virgl' "$S" && ok "WebGL renders through the virgl driver: $(sed -n 's/^FXGL //p' "$S" | head -n1)" || bad "WebGL renderer line is not virgl"
    grep -aq 'libEGL debug: using driver virtio_gpu' "$S" && ok "Mesa EGL picked the virtio_gpu driver" || bad "no virtio_gpu EGL driver line"
    [ "$commits" -ge 1 ] && ok "wayd imported $commits dmabuf commits from Firefox" || bad "wayd saw no dmabuf commit"
else
    [ "$commits" = 0 ] && ok "COUNTER-PROOF: software WebRender sends no dmabuf commit" || bad "software run sent $commits dmabuf commits"
fi
summary_emit "$pass" "$fail" 0
[ "$fail" = 0 ]
