#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin MESAEGL
WD=${MESA_PROBE_WD:-/root/fxhp}
PKG=${MESA_PKG:-$WD/mesa-virgl-26.1.6}
OUT=${1:?output directory}
APK_URL=https://dl-cdn.alpinelinux.org/alpine/v3.24/community/x86_64/weston-clients-14.0.2-r5.apk
APK_SHA256=9b8ee28e3217c281244691c9496e86cc3eb1a4bbcd94c3109b8cc0fad0a5ccc1
T=$(mktemp -d)
XPID=""
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$T"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
field() { sed -n "s/^$1=\(.*\)/\1/p" "$T/verdict.txt" | head -n1; }
if [ -z "${KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$T/k.mb" --stufe 0 > "$T/build.txt" 2>&1 || { tail -5 "$T/build.txt"; summary_emit 0 1 1; exit 1; }
    KERNEL=$T/k.mb
fi
[ -f "$PKG/files.tsv" ] || { bad "no Mesa package at $PKG (tools/mesa/build.sh)"; summary_emit "$pass" "$fail" 1; exit 1; }
mkdir -p "$OUT"
curl -fsS -m 120 -o "$T/wc.apk" "$APK_URL" || { bad "download failed"; summary_emit "$pass" "$fail" 1; exit 1; }
[ "$(sha256sum "$T/wc.apk" | cut -d' ' -f1)" = "$APK_SHA256" ] && ok "weston-clients apk matches its sha256 pin" || { bad "apk hash differs"; summary_emit "$pass" "$fail" 1; exit 1; }
mkdir -p "$T/x" && tar -xzf "$T/wc.apk" -C "$T/x" 2>/dev/null
[ -x "$T/x/usr/bin/weston-simple-egl" ] && ok "weston-simple-egl is in the apk" || { bad "weston-simple-egl missing"; summary_emit "$pass" "$fail" 2; exit 1; }
Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$T/xdisplay" >/dev/null 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$T/xdisplay" ] && break; sleep 0.1; done
export DISPLAY=":$(head -n1 "$T/xdisplay")"
EXTRA="$(python3 -I tools/mesa/extra.py "$PKG" "$WD/fxrun/spec.txt") /usr/bin/weston-simple-egl=$T/x/usr/bin/weston-simple-egl@755 /etc/eglc.sh=$PWD/tools/mesa/guest-egl-client.sh@755"
env GUI=1 DISPLAY="$DISPLAY" KERNEL="$KERNEL" EXTRA="$EXTRA" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace script=sh /etc/fx.sh;exit" \
    QEMU_EXTRA="-vga none -device virtio-vga-gl -display gtk,gl=on" \
    /root/jarvis/bin/heavy bash tools/linuxapps/run.sh "$WD" tools/mesa/guest-egl.sh "$OUT" > "$OUT/run.log" 2>&1
S=$OUT/ser.clean
python3 -I tools/mesa/eglcheck.py "$S" > "$T/verdict.txt" 2>&1
cat "$T/verdict.txt"
[ "$(field commits_ok)" = 1 ] && ok "the Mesa EGL client rendered on the host GPU and wayd pulled the expected centre colour ($(field samples))" || bad "no dmabuf commits with the expected centre colour ($(field samples))"
[ "$(field virgl_driver)" -ge 1 ] 2>/dev/null && ok "Mesa picked the virtio_gpu (virgl) driver on our render node" || bad "Mesa did not pick the virtio_gpu driver"
[ "$(field import_failed)" = 0 ] && ok "wayd imported every client buffer" || bad "wayd failed to import $(field import_failed) buffers"
[ "$(field client_errors)" = 0 ] && ok "the client printed no error with the dmabuf argument" || bad "client errors with the dmabuf argument: $(field client_errors)"
[ "$(field dmabuf_without_arg)" = 0 ] && [ "$(field plain_connected)" -ge 1 ] 2>/dev/null && ok "COUNTER-PROOF: with a wayd without the dmabuf argument the same client never delivers a dmabuf buffer" || bad "counter-proof: $(field dmabuf_without_arg) dmabuf commits, $(field plain_connected) client connections without the argument"
summary_emit "$pass" "$fail" 7
