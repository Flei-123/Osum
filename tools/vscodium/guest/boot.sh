export PATH=/usr/bin:/bin:/usr/sbin:/sbin
wayd /tmp/wayland-0 2000000000 0 &
sleep 3
busybox mkdir -p /home/dev/proj /run/user/1000
printf 'hello\n' > /home/dev/proj/a.txt
busybox chown -R 1000:1000 /home/dev /run/user/1000
busybox chmod 700 /run/user/1000
busybox chmod 777 /tmp /tmp/wayland-0
busybox su dev -c "bash /etc/vsc-session.sh"
echo FX-END
