#!/usr/bin/env bash
# Pointer script for csdbar.sh: drag the tab strip, resize at the right edge, maximize and minimize with the
# Firefox buttons. Coordinates are for the 1280x800 guest screen and the 1204x712 window at (46,23).
set -uo pipefail
OUT=${1:?outdir}
SOCK=${2:?monitor socket}
mon() { printf '%s\n' "$1" | socat - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; }
shot() { mon "screendump $OUT/$1.ppm"; sleep 3; }
# The guest pointer starts at the screen centre. QEMU delivers big relative moves slowly in 127-px packets (a -2000 reset
# arrives seconds late and corrupts the next move), so the script tracks the position itself and moves in small steps.
PX=640
PY=400
step_move() {
    mon "mouse_move $1 $2"; sleep 0.4
    PX=$((PX + $1)); PY=$((PY + $2))
}
goto() {
    local tx=$1 ty=$2 d
    while [ "$PX" -ne "$tx" ] || [ "$PY" -ne "$ty" ]; do
        local dx=$((tx - PX)) dy=$((ty - PY))
        [ "$dx" -gt 100 ] && dx=100; [ "$dx" -lt -100 ] && dx=-100
        [ "$dy" -gt 100 ] && dy=100; [ "$dy" -lt -100 ] && dy=-100
        step_move "$dx" "$dy"
    done
    sleep 2
}
press_move_release() {
    mon "mouse_button 1"; sleep 1
    local n=0
    while [ "$n" -lt 6 ]; do step_move $(($1 / 6)) $(($2 / 6)); n=$((n + 1)); done
    mon "mouse_button 0"; sleep 4
}
click() { mon "mouse_button 1"; sleep 0.5; mon "mouse_button 0"; sleep 5; }
# Window geometry is read back from the screenshots: the drag does not move the window by exactly the pointer delta.
box() { read -r BX0 BY0 BX1 BY1 < <(python3 -I tools/linuxapps/csdcheck.py --bbox "$OUT/$1.ppm"); }
CAPTION_MID_Y=22        # button row centre below the window top
MAX_BTN_FROM_RIGHT=60   # Firefox caption buttons: close 22, maximize 60, minimize 97 px left of the right edge
MIN_BTN_FROM_RIGHT=97
EDGE_INSET=2
goto 850 45; press_move_release -30 40; shot moved; box moved
goto $((BX1 - EDGE_INSET)) $(((BY0 + BY1) / 2)); press_move_release -102 0; shot resized; box resized
goto $((BX1 - MAX_BTN_FROM_RIGHT)) $((BY0 + CAPTION_MID_Y)); click; shot maximized; box maximized
goto $((BX1 - MIN_BTN_FROM_RIGHT)) $((BY0 + CAPTION_MID_Y)); click; shot minimized
