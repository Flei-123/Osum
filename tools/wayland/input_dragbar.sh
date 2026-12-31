# SPDX-License-Identifier: GPL-2.0-only
# Section of tools/wayland/input.sh for DRAGBAR_ONLY=1 (sourced: same boot and helpers): a drag picture taken past
# every window of its program, onto the task bar.
BAR_ROWS=60
BAR_X=134 # the start island of the task bar
MIN_ICON_PX=200

bar_magenta() { # ppm -> magenta pixels within the lowest BAR_ROWS rows
    python3 -I - "$1" "$BAR_ROWS" <<'PYEOF'
import sys
data = open(sys.argv[1], 'rb').read()
width = int(data.split(None, 4)[1])
rows = data[-width * int(sys.argv[2]) * 3:]
print(sum(rows[i:i + 3] == b'\xff\x00\xff' for i in range(0, len(rows), 3)))
PYEOF
}
shot() {
    printf 'screendump %s\n' "$1" | timeout 20 socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
    sleep 2
}
drive() { # monitor script
    python3 tools/wm/monitor.py "$SOCK" "$1" > /dev/null 2>&1
    sleep 3
}

waitfor "==W-READY==" 400 && ok "the drag source is up" || bad "the script did not get ready"
sleep 3
shot "$TMPD/empty.ppm"
screen_h=$(python3 -I -c 'import sys; print(int(open(sys.argv[1], "rb").read().split(None, 4)[2]))' "$TMPD/empty.ppm")
focusclick B 0
keys d
has "$(L B)" "dnd armed" "B: the D key armed the drag"
python3 tools/themestore/click.py "$(gx 0 40),$(gy 0 30)>$BAR_X,$((screen_h - 24))" | head -n -3 > "$TMPD/d1.txt"
drive "$TMPD/d1.txt"
shot "$TMPD/iconbar.ppm"
has "$(L B)" "dnd start_drag" "B started a drag towards the task bar"
grep -qa "taskbar: island" "$TMPD/ser.txt" && ok "the task bar is up" || bad "no task bar, nothing to lie above"
grep -qa "wm: popup id=[0-9]* kind=4" "$TMPD/ser.txt" && ok "the server raised the drag picture" \
    || bad "no 'wm: popup ... kind=4'"
n=$(bar_magenta "$TMPD/iconbar.ppm")
[ "$n" -gt "$MIN_ICON_PX" ] && ok "the drag icon lies above the task bar ($n px)" \
    || bad "drag icon under the task bar ($n magenta px)"
printf 'mouse_button 0\nwarte 2\n' > "$TMPD/d2.txt"
drive "$TMPD/d2.txt"
shot "$TMPD/released.ppm"
n=$(bar_magenta "$TMPD/released.ppm")
[ "$n" = 0 ] && ok "nothing of the drag icon stays after the release" || bad "$n magenta px left on the task bar"

printf 'quit\n' | socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
wait "$QPID" 2>/dev/null
[ -n "${KEEPSER:-}" ] && clean > "$KEEPSER"
echo "WL-DRAGBAR: $pass passed, $fail failed"
[ "$fail" = 0 ]
