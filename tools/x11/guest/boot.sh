setsess 1000
lxapp x11probe start
echo "X11 start rc=$?"
busybox tail -f /run/xfx-1000/lx-x11probe.log &
# drive.py clicks where the display server says the windows are; the server logs to its own file.
busybox tail -f /var/log/wayd.log &
busybox sh /etc/x11-wait.sh
lxapp x11probe stop
sleep 8
busybox sh /etc/x11-after.sh
echo FX-END
