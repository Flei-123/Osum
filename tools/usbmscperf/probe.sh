#!/usr/bin/env bash
set -uo pipefail
IMG=${1:?img}; SECS=${2:-120}; MODE=${3:-xhci}; BPS=${BPS:-35000000}; IOPS=${IOPS:-2000}
D=$(mktemp -d); trap 'kill $QP 2>/dev/null; rm -rf "$D"' EXIT
cp --reflink=auto "$IMG" "$D/stick.img"; cp /usr/share/OVMF/OVMF_VARS_4M.fd "$D/vars.fd"
THR=(-object "throttle-group,id=tg,x-bps-total=$BPS,x-iops-total=$IOPS" -blockdev "driver=file,node-name=sf,filename=$D/stick.img" -blockdev "driver=raw,node-name=sr,file=sf" -blockdev "driver=throttle,node-name=stick,throttle-group=tg,file=sr")
[ "$BPS" = 0 ] && THR=(-blockdev "driver=file,node-name=sf,filename=$D/stick.img" -blockdev "driver=raw,node-name=stick,file=sf")
case $MODE in
xhci) DEV=(-device qemu-xhci,id=xh1 -device usb-storage,bus=xh1.0,drive=stick,bootindex=0 -device usb-kbd,bus=xh1.0);;
ahci) DEV=(-device ich9-ahci,id=ahci -device ide-hd,drive=stick,bus=ahci.0,bootindex=0);;
esac
qemu-system-x86_64 -machine q35 -accel kvm -cpu host -smp 4 -m 2048 \
 -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file=$D/vars.fd \
 "${THR[@]}" "${DEV[@]}" -device virtio-vga -serial file:$D/ser.txt -monitor unix:$D/mon,server,nowait -display none -no-reboot >$D/q.log 2>&1 &
QP=$!
sleep "$SECS"
printf 'screendump %s/s.ppm\n' "$D" | socat - UNIX-CONNECT:$D/mon >/dev/null; sleep 2
python3 -I -c "from PIL import Image; Image.open('$D/s.ppm').save('${OUT:-/tmp/probe}.png')"
tr -cd '\11\12\15\40-\176' < $D/ser.txt > "${OUT:-/tmp/probe}.ser"
