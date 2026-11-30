#!/bin/sh
mount -t proc proc /proc
mount -t sysfs sys /sys
[ -e /dev/zero ] || mount -t devtmpfs dev /dev
echo 1 > /proc/sys/kernel/sysrq
modprobe virtio_gpu 2>/dev/null
sleep 2
mkdir -p /mnt
FXL=$(sed "s/.*fxl=\([a-z]*\).*/\1/" /proc/cmdline); mount -L $FXL /mnt
mount --bind /proc /mnt/proc
mount --bind /dev /mnt/dev
mount --bind /sys /mnt/sys
mount -t tmpfs tmp /mnt/tmp
mkdir -p /mnt/dev/shm
mount -t tmpfs shm /mnt/dev/shm
ls /dev/dri
chroot /mnt /bin/sh /etc/fx-deqp.sh
echo o > /proc/sysrq-trigger
