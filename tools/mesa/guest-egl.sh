echo "EGLG begin"
wayd /tmp/wayland-0 2000000000 20000 t d &
sleep 3
busybox sh /etc/eglc.sh /tmp/wayland-0 a
wayd /tmp/wayland-1 2000000000 20000 t &
sleep 3
busybox sh /etc/eglc.sh /tmp/wayland-1 b
echo FX-END
