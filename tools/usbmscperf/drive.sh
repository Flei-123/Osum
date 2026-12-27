#!/usr/bin/env bash
set -uo pipefail
IMG=${1:?img}; MODE=${2:-xhci}; ENTRY=${ENTRY:-default}; BPS=${BPS:-35000000}; IOPS=${IOPS:-2000}
PASSWORD=${PASSWORD:-startkennwort}; WAIT_DESKTOP=${WAIT_DESKTOP:-240}
D=$(mktemp -d); trap 'kill $QP 2>/dev/null; rm -rf "$D"' EXIT
cp --reflink=auto "$IMG" "$D/stick.img"; cp /usr/share/OVMF/OVMF_VARS_4M.fd "$D/vars.fd"
if [ "$ENTRY" = modfs ]; then
    mcopy -i "$D/stick.img@@1048576" ::/osboot.cfg "$D/osboot.cfg"
    python3 -I - "$D/osboot.cfg" <<'PY'
import sys,re
p=sys.argv[1]; t=open(p).read()
t=t.replace("\ncmdline osum vfs","\ncmdline modfs osum vfs",1)
open(p,"w").write(t)
PY
    mcopy -o -i "$D/stick.img@@1048576" "$D/osboot.cfg" ::/osboot.cfg
fi
if [ "$BPS" = 0 ]; then THR=(-blockdev "driver=file,node-name=sf,filename=$D/stick.img" -blockdev "driver=raw,node-name=stick,file=sf")
else THR=(-object "throttle-group,id=tg,x-bps-total=$BPS,x-iops-total=$IOPS" -blockdev "driver=file,node-name=sf,filename=$D/stick.img" -blockdev "driver=raw,node-name=sr,file=sf" -blockdev "driver=throttle,node-name=stick,throttle-group=tg,file=sr"); fi
case $MODE in
xhci) DEV=(-device qemu-xhci,id=xh1 -device usb-storage,bus=xh1.0,drive=stick,bootindex=0 -device usb-kbd,bus=xh1.0);;
ahci) DEV=(-device ich9-ahci,id=ahci -device ide-hd,drive=stick,bus=ahci.0,bootindex=0 -device qemu-xhci,id=xh1 -device usb-kbd,bus=xh1.0);;
esac
qemu-system-x86_64 -machine q35 -accel kvm -cpu host -smp 4 -m 2048 \
 -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file=$D/vars.fd \
 "${THR[@]}" "${DEV[@]}" -device virtio-vga -serial file:$D/ser.txt -monitor unix:$D/mon,server,nowait -display none -no-reboot >$D/q.log 2>&1 &
QP=$!
mon() { printf '%s\n' "$1" | timeout 10 socat -t10 - UNIX-CONNECT:$D/mon >/dev/null 2>&1; }
now() { date +%s.%N; }
blockstats() { printf 'info blockstats\n' | timeout 10 socat -t10 - UNIX-CONNECT:$D/mon 2>/dev/null | tr -d '\r' > "$D/bs.txt"; echo "$1 $(tr ' ' '\n' < "$D/bs.txt" | awk -F= '/^rd_operations=/{if($2>o)o=$2} /^rd_bytes=/{if($2>b)b=$2} END{print "rd_ops=" o, "rd_bytes=" b}')"; }
wait_line() { local t=0; while [ "$t" -lt $(( $2 * 10 )) ]; do grep -aq "$1" "$D/ser.txt" 2>/dev/null && return 0; kill -0 $QP 2>/dev/null || return 1; sleep 0.1; t=$((t+1)); done; return 1; }
T0=$(now)
wait_line 'glogin: ready' 200 || { echo "no login screen"; exit 1; }
blockstats at_login_screen
T1=$(now); echo "login_screen_s=$(echo "$T1 - $T0" | bc)"
sleep 4
for ((i=0;i<${#PASSWORD};i++)); do mon "sendkey ${PASSWORD:$i:1}"; sleep ${KEYGAP:-0.4}; done
mon "sendkey ret"; T2=$(now)
wait_line "${DESKTOP_LINE:-wmplug: reg hotkey}" "$WAIT_DESKTOP" && { T3=$(now); echo "login_to_taskbar_s=$(echo "$T3 - $T2" | bc)"; } || echo "login_to_taskbar_s=TIMEOUT>$WAIT_DESKTOP"
thread_ticks() { for t in /proc/$QP/task/*; do echo "$(basename $t) $(cat $t/comm | tr ' ' _) $(awk '{print $14+$15}' $t/stat)"; done; }
cpu_ticks() { awk '{print $14+$15}' /proc/$QP/stat 2>/dev/null || echo 0; }
blockstats at_desktop; C0=$(cpu_ticks); thread_ticks > "$D/th0.txt"; sleep "${SETTLE:-30}"; C1=$(cpu_ticks); thread_ticks > "$D/th1.txt"; blockstats after_settle
join -j1 "$D/th0.txt" "$D/th1.txt" 2>/dev/null | awk -v hz=$(getconf CLK_TCK) -v w=${SETTLE:-30} '$5-$3>0{printf "thread %s %s cpu_pct=%.1f\n",$1,$2,($5-$3)*100/(hz*w)}'
echo "idle_host_cpu_pct=$(echo "scale=1; ($C1 - $C0) * 100 / ($(getconf CLK_TCK) * ${SETTLE:-30})" | bc)"
mon "screendump $D/s.ppm"; sleep 2
python3 -I -c "from PIL import Image; Image.open('$D/s.ppm').save('${OUT:-/tmp/drive}.png')" 2>/dev/null
tr -cd '\11\12\15\40-\176' < $D/ser.txt > "${OUT:-/tmp/drive}.ser"
echo "alive=$(kill -0 $QP 2>/dev/null && echo yes || echo no)"
