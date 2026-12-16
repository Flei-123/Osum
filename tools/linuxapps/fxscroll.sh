#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir}
OUT=${2:?outdir}
mkdir -p "$OUT"
SOCK="$OUT/mon.sock"
mon() { printf '%s\n' "$1" | socat - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; }
python3 -I tools/linuxapps/fxscrollpage.py > "$OUT/long.html"
for name in $(compgen -v FXS_); do printf '%s=%q\n' "$name" "${!name}"; done > "$OUT/fxs-guest.sh"
USERJS=assets/xfx/user.js
GL_EXTRA=""
GL_QEMU=""
WAYD_ARGS=""
XPID=""
T=$(mktemp -d)
if [ -n "${FXS_GL:-}${FXS_GPU:-}" ]; then
    Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$T/xdisplay" >/dev/null 2>&1 &
    XPID=$!
    for _ in $(seq 50); do [ -s "$T/xdisplay" ] && break; sleep 0.1; done
    export DISPLAY=":$(head -n1 "$T/xdisplay")"
    GL_QEMU="-vga none -device virtio-vga-gl -display gtk,gl=on"
    WAYD_ARGS="t"
fi
if [ -n "${FXS_GPU:-}" ]; then
    PKG=${MESA_PKG:-$WD/mesa-virgl-26.1.6}
    GL_EXTRA="$(python3 -I tools/mesa/extra.py "$PKG" "$WD/fxrun/spec.txt") /usr/lib/firefox/defaults/pref/autoconfig.js=$PWD/tools/mesa/fxgpu-autoconfig.js@644 /usr/lib/firefox/fxgpu.cfg=$PWD/tools/mesa/fxgpu.cfg@644"
    { grep -v 'webrender' assets/xfx/user.js; cat tools/mesa/fxgpu-user.js; } > "$OUT/user.js"
    USERJS=$OUT/user.js
    WAYD_ARGS="t d"
    echo 'export MOZ_WEBRENDER=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1 EGL_LOG_LEVEL=debug' >> "$OUT/fxs-guest.sh"
fi
cat tools/linuxapps/guest-fxscroll.sh >> "$OUT/fxs-guest.sh"
sed "1s|.*|wayd /tmp/wayland-0 2000000000 0 $WAYD_ARGS \&|" tools/linuxapps/guest-fxscroll-boot.sh > "$OUT/fxs-boot.sh"
SAMPLER_ARGS=""
if [ -n "${FXS_SAMPLE:-}" ]; then
    SAMPLER_ARGS="-chardev socket,id=m2,path=$OUT/mon2.sock,server=on,wait=off -mon chardev=m2,mode=readline"
    date +%s.%N > "$OUT/sampler-t0.txt"
    python3 -I tools/linuxapps/prof/hmpsample.py "$OUT/mon2.sock" "$OUT/samples.txt" "${TMO:-900}" > /dev/null 2>&1 &
    SAMPLER=$!
fi
(
    j=0
    until grep -qa 'load=1' "$OUT/ser.txt" 2>/dev/null || [ "$j" -ge "${FXS_LOADWAIT:-600}" ]; do sleep 2; j=$((j + 2)); done
    sleep "${FXS_SETTLE:-20}"
    mon "screendump $OUT/loaded.ppm"; sleep 2
    mon "sendkey f12"; sleep 2
    mon "mouse_move ${FXS_POINTER:-20 20}"; sleep 2
    mon "sendkey f12"; sleep 6
    date +%s.%N > "$OUT/wheel-t0.txt"
    for n in $(seq 1 "${FXS_WHEELS:-40}"); do mon "mouse_move 0 0 -1"; sleep "${FXS_WHEELGAP:-0.3}"; done
    date +%s.%N > "$OUT/wheel-t1.txt"
    sleep 2
    mon "sendkey f12"; sleep 3
    mon "screendump $OUT/scrolled.ppm"; sleep 2
    for n in $(seq 1 "${FXS_PGS:-15}"); do mon "sendkey pgdn"; sleep 0.3; done
    sleep 2
    mon "sendkey f12"; sleep 3
    mon "sendkey f9"
) &
DP=$!
trap 'kill $DP ${SAMPLER:-} ${XPID:-} 2>/dev/null; rm -rf "$T"' EXIT
GUI=1 DONE=FX-END BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-900} MEM=${MEM:-3072} \
    EXTRA="/usr/share/xfx/@755 /usr/share/xfx/user.js=$USERJS@644 /etc/fx3.sh=$OUT/fxs-guest.sh@755 /etc/long.html=$OUT/long.html@644 $GL_EXTRA" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus nic nip=10.0.2.15/24 ngw=10.0.2.2 ${KARGS_EXTRA:-} script=sh /etc/fx.sh;exit" \
    QEMU_EXTRA="-netdev user,id=n0 -device e1000,netdev=n0 $SAMPLER_ARGS $GL_QEMU" \
    bash tools/linuxapps/run.sh "$WD" "$OUT/fxs-boot.sh" "$OUT"
python3 -I tools/linuxapps/fxscrollstat.py "$OUT/ser.clean"
