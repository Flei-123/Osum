#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: Firefox's app menu and context menu next to a running task bar, with wayd under the session user id (1000).
#
#   /root/jarvis/bin/heavy bash tools/linuxapps/fxmenu.sh <prepared firefox workdir> <outdir>
#
# The workdir comes from tools/linuxapps/prep-firefox.sh and is only read. fxmenucheck.py judges serial lines and
# screenshots.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin fxmenu
trap 'summary_guard; kill ${DP:-} 2>/dev/null; summary_exit_status || exit 1' EXIT
WD=${1:?workdir}
OUT=${2:?outdir}
mkdir -p "$OUT"
SOCK="$OUT/mon.sock"

mon() { printf '%s\n' "$1" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; }
shot() { mon "screendump $OUT/$1.ppm"; sleep 3; }
press() { # x y button (1 = left, 2 = right)
    python3 tools/themestore/click.py "$1,$2" | sed "s/^mouse_button 1\$/mouse_button $3/" > "$OUT/click.txt"
    python3 tools/wm/monitor.py "$SOCK" "$OUT/click.txt" > /dev/null 2>&1
    sleep "${FXMENU_WAIT:-8}"
}
# the pointer must not lie on a menu in a screenshot: its dark outline would count as a black border
park() {
    python3 tools/themestore/click.py "$PARK" | grep -v -e '^mouse_button' -e '^warte' > "$OUT/park.txt"
    python3 tools/wm/monitor.py "$SOCK" "$OUT/park.txt" > /dev/null 2>&1
    sleep 3
}
key() { mon "sendkey $1"; sleep "${2:-5}"; }
mark() { echo "== $1" >> "$OUT/marks.txt"; wc -l < "$OUT/ser.txt" >> "$OUT/marks.txt"; }
field() { sed -E "s/.* $1=([0-9]+).*/\1/" <<< "$2"; }

drive() {
    local i=0 window left top width height near_bar
    until grep -qa 'FXLOAD' "$OUT/ser.txt" 2>/dev/null; do
        sleep 2; i=$((i + 2)); [ "$i" -gt 900 ] && return
    done
    sleep "${FXMENU_SETTLE:-30}"
    window=$(grep -ao "wayd: window c=0 x=[0-9]* y=[0-9]* inx=[0-9]* iny=[0-9]* w=[0-9]* h=[0-9]*" "$OUT/ser.txt" | tail -1)
    left=$(( $(field x "$window") + $(field inx "$window") ))
    top=$(( $(field y "$window") + $(field iny "$window") ))
    width=$(field w "$window"); height=$(field h "$window")

    # the lowest page rows the task bar leaves free
    near_bar=$(( $(field y "$(grep -ao "taskbar: island 0 x=[0-9]* y=[0-9]*" "$OUT/ser.txt" | tail -1)") - 12 ))
    PARK="$((left + width / 2)),$((top + height / 2))"

    park; shot base
    mark app; press $((left + width - ${FXMENU_BURGER_RIGHT:-22})) $((top + ${FXMENU_BURGER_TOP:-62})) 1; park; shot app
    mark app-key; key down; key down; shot app-key
    mark app-esc; key esc; shot app-esc
    mark context-base; park; shot context-base
    mark context; press $((left + 100)) "$near_bar" 2; park; shot context
    mark context-key; key down; key down; shot context-key
    mark context-switch; key alt-tab 8
    mark context-back; key alt-tab 8
    mark context-again-base; park; shot context-again-base
    mark context-again; press $((left + 100)) "$near_bar" 2; park; shot context-again
    mark context-beside; press $((left + width / 2)) $((top + height / 3)) 1; park; shot context-beside
    mark end
    mon quit
}

: > "$OUT/marks.txt"
drive &
DP=$!
. tools/lib/firnenv.sh
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$OUT/asuid" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/asuid.c || exit 1
printf 'on\n' > "$OUT/uitrace"
GUI=1 GUI_EXTRA=taskbar DONE=FX-END BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-1500} MEM=${MEM:-3072} \
    EXTRA="/etc/fx3.sh=$PWD/tools/linuxapps/guest-fxmenu.sh@755 /bin/asuid=$OUT/asuid@755 /etc/uitrace=$OUT/uitrace@644" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" tools/linuxapps/guest-fxmenu-boot.sh "$OUT" > "$OUT/run.log" 2>&1
wait "$DP" 2>/dev/null
python3 -I tools/linuxapps/fxmenucheck.py "$OUT" | tee "$OUT/checks.txt"
pass=$(grep -c '^PASS' "$OUT/checks.txt")
fail=$(grep -c '^FAIL' "$OUT/checks.txt")
summary_emit "$pass" "$fail" 15
