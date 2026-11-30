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
cat tools/linuxapps/guest-fxscroll.sh >> "$OUT/fxs-guest.sh"
(
    i=0
    until grep -qa 'wayd: window c=' "$OUT/ser.txt" 2>/dev/null; do sleep 2; i=$((i + 2)); [ "$i" -gt 1500 ] && exit 0; done
    j=0
    until grep -qa 'load=1' "$OUT/ser.txt" 2>/dev/null || [ "$j" -ge "${FXS_LOADWAIT:-300}" ]; do sleep 2; j=$((j + 2)); done
    sleep "${FXS_SETTLE:-20}"
    mon "screendump $OUT/loaded.ppm"; sleep 2
    mon "sendkey f12"; sleep 2
    mon "mouse_move 500 300"; sleep 2
    mon "sendkey f12"; sleep 6
    for n in $(seq 1 "${FXS_WHEELS:-40}"); do mon "mouse_move 0 0 -1"; sleep "${FXS_WHEELGAP:-0.3}"; done
    sleep 2
    mon "sendkey f12"; sleep 3
    mon "screendump $OUT/scrolled.ppm"; sleep 2
    for n in $(seq 1 "${FXS_PGS:-15}"); do mon "sendkey pgdn"; sleep 0.3; done
    sleep 2
    mon "sendkey f12"; sleep 3
    mon "sendkey f9"
) &
DP=$!
trap 'kill $DP 2>/dev/null' EXIT
GUI=1 DONE=FX-END BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-900} MEM=${MEM:-3072} \
    EXTRA="/usr/share/xfx/@755 /usr/share/xfx/user.js=assets/xfx/user.js@644 /etc/fx3.sh=$OUT/fxs-guest.sh@755 /etc/long.html=$OUT/long.html@644" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus nic phases nip=10.0.2.15/24 ngw=10.0.2.2 ${KARGS_EXTRA:-} script=sh /etc/fx.sh;exit" \
    QEMU_EXTRA="-netdev user,id=n0 -device e1000,netdev=n0" \
    bash tools/linuxapps/run.sh "$WD" tools/linuxapps/guest-fx3-boot.sh "$OUT"
