# After the session was stopped: the X server must be gone with it. Then the counter-proof: without the X11 package
# the launcher announces no display.
B=/bin/busybox
left=$($B pidof xwayland-satellite Xwayland)
echo "X11 left-after-stop=${left:-none}"
$B rm /usr/bin/xwayland-satellite
rm /tmp/x11-probes.log
/bin/lxapp x11probe start
$B sleep 10
$B grep "X11 env" /tmp/x11-probes.log | $B sed 's/^X11 env/X11 without-package/'
/bin/lxapp x11probe stop
