wayd /tmp/wayland-0 2000000000 0 trace &
/bin/pulsed > /tmp/pulsed.log 2>&1 &
sleep 3
busybox sh /etc/probe.sh &
sleep 100000
