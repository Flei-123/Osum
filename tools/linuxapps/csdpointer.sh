# Pointer helpers shared by the csdsteps*.sh scripts (sourced). Needs OUT and SOCK from the caller.
# Caption row geometry comes from the native frame tokens (tools/gtktheme/nativetokens.py), CSD_SCALE_PCT = UI scale (default 100).
eval "$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/../gtktheme/nativetokens.py" --shell "${CSD_SCALE_PCT:-100}")"
# CSD_SCREEN_W/CSD_SCREEN_H: guest screen size (the pointer starts at its centre), default 1280x800.
mon() { printf '%s\n' "$1" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; }
shot() { mon "screendump $OUT/$1.ppm"; sleep 3; }
# The guest pointer starts at the screen centre. QEMU delivers big relative moves slowly in 127-px packets (a -2000 reset
# arrives seconds late and corrupts the next move), so the script tracks the position itself and moves in small steps.
PX=$((${CSD_SCREEN_W:-1280} / 2))
PY=$((${CSD_SCREEN_H:-800} / 2))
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
