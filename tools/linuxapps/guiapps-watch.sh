#!/usr/bin/env bash
set -uo pipefail
RUN=${1:?run directory with ser.txt and mon.sock}
SHOTS=${2:?screenshot directory}
shift 2
SOCK="$RUN/mon.sock"
CAP=${GUIAPPS_MARKERCAP:-240}
BOOT_CAP=${GUIAPPS_BOOTCAP:-3000}
mon() { printf '%s\n' "$1" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; }
wait_for() {
    local cap=$1 i=0
    shift
    until "$@"; do
        sleep 1
        i=$((i + 1))
        [ "$i" -gt "$cap" ] && return 1
    done
    return 0
}
marker() { grep -qaF -- "$1" "$RUN/ser.txt" 2>/dev/null; }
wait_marker() { wait_for "$CAP" marker "$1"; }
wait_for "$BOOT_CAP" test -S "$SOCK" || exit 1
wait_for "$BOOT_CAP" marker "${GUIAPPS_BASEMARK:-GUIAPP basedone}" || exit 1
HERE=$(cd "$(dirname "$0")" && pwd)
STEPS_DIR=${GUIAPPS_STEPS:-}
window_count() { grep -ac 'wayd: window c=' "$RUN/ser.txt"; }
more_windows_than() { [ "$(window_count)" -gt "$1" ]; }
# The shot marker ends the wait too: an app that dies without a window must not stall the following ones.
window_or_shot() { more_windows_than "$1" || marker "GUIAPP shot $2"; }
# Host-side start time: from the guest's begin marker to the first new wayd window.
time_window() {
    wait_marker "GUIAPP begin $1" || return 1
    local before after=none started=$SECONDS
    before=$(window_count)
    wait_for "$CAP" window_or_shot "$before" "$1"
    if more_windows_than "$before"; then after=$((SECONDS - started)); fi
    echo "$1 window_after_s=$after" >> "$SHOTS/timing.txt"
}
# A steps file (per app, else default.steps) drives the app: dialogs, save, reopen. Without one, two keys are typed.
drive() {
    local file="$STEPS_DIR/$1.steps"
    [ -r "$file" ] || file="$STEPS_DIR/default.steps"
    if [ -n "$STEPS_DIR" ] && [ -r "$file" ]; then
        sed "s#@SHOT@#$SHOTS/$1#g;s#@NAME@#$1#g" "$file" > "$SHOTS/$1.steps"
        python3 -I "$HERE/sendkeys.py" "$SOCK" --file "$SHOTS/$1.steps"
    else
        for key in h i; do mon "sendkey $key"; sleep 1; done
    fi
}
for name in "$@"; do
    time_window "$name"
    wait_marker "GUIAPP shot $name" || exit 1
    mon "screendump $SHOTS/$name.ppm"
    wait_marker "GUIAPP keys $name" || exit 1
    sleep 1
    mon "screendump $SHOTS/$name-pre.ppm"
    drive "$name"
    sleep 3
    mon "screendump $SHOTS/$name-typed.ppm"
    wait_marker "GUIAPP shot2 $name" || exit 1
done
