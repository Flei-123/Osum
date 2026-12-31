# The X server is a child of the display server, which the apps of a session share: it outlives one app and must be
# gone with the display server. Then the counter-proof: without the X11 package the launcher announces no display.
B=/bin/busybox
$B pidof xwayland-satellite > /dev/null && echo "X11 after-app-stop server=running"
$B kill $($B pidof wayd)
$B sleep 5
left=$($B pidof xwayland-satellite Xwayland)
echo "X11 left-after-session=${left:-none}"
$B rm /usr/bin/xwayland-satellite
rm /tmp/x11-probes.log
/bin/lxapp x11probe start
$B sleep 10
$B grep "X11 env" /tmp/x11-probes.log | $B sed 's/^X11 env/X11 without-package/'
/bin/lxapp x11probe stop
