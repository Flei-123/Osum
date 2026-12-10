echo "FXGPU begin"
wayd /tmp/wayland-0 2000000000 20000 t d &
sleep 3
busybox sh /etc/fxg.sh &
sleep 400
