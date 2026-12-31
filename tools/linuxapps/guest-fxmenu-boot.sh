taskbar &
chmod 777 /tmp
asuid 1000 /bin/wayd /tmp/wayland-0 2000000000 &
sleep 3
busybox sh /etc/fx3.sh &
sleep 1000
echo FX-END
