setsess 1000
lxapp x11probe start
echo "X11 start rc=$?"
busybox tail -f /var/log/lx-x11probe.log &
busybox sh /etc/x11-wait.sh
lxapp x11probe stop
sleep 8
busybox sh /etc/x11-after.sh
echo FX-END
