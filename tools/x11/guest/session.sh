# The Linux app of the x11 gate. lxrun starts it as the session user with the launcher's environment, so DISPLAY is
# whatever a real Linux app gets.
export PATH=/usr/bin:/bin
B=/bin/busybox
LOG=/tmp/x11-probes.log
: > $LOG
$B tail -f $LOG &

# Waits until a probe has printed the text, at most $2 seconds.
await() {
    n=0
    while ! $B grep -q "$1" $LOG && [ $n -lt $2 ]; do $B sleep 1; n=$((n + 1)); done
}
server() { $B pidof xwayland-satellite > /dev/null && echo running || echo none; }

echo "X11 env DISPLAY=${DISPLAY:-unset} session=${XDG_SESSION_TYPE:-unset}" >> $LOG
[ -n "${DISPLAY:-}" ] || { echo "X11 no display" >> $LOG; exit 0; }

# gtk3 on Wayland is the other end of the clipboard; it must not start the X server.
GDK_BACKEND=wayland /usr/bin/clipprobe-gtk3 wayland >> $LOG 2>&1 &
await "PROBE wayland window" 90
$B sleep 3
echo "X11 before-first-x-client server=$(server)" >> $LOG
# GTK 2 has no Wayland backend: this connect is what starts the server.
GDK_BACKEND=x11 /usr/bin/clipprobe-gtk2 x11 >> $LOG 2>&1 &
await "PROBE x11 window" 180
echo "X11 after-first-x-client server=$(server)" >> $LOG

await "PROBE x11 paste=" 600
/usr/bin/xterm -title xterm -fa "DejaVu Sans Mono" -fs 10 -geometry 40x10 -e $B sh /usr/bin/x11-xterm.sh >> $LOG 2>&1 &
await "PROBE xterm mouse=" 300
echo "X11 session-done" >> $LOG
$B sleep 100000
