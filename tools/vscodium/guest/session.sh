export HOME=/home/dev XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=/tmp/wayland-0 XDG_SESSION_TYPE=wayland
export PATH=/usr/bin:/bin FONTCONFIG_FILE=/etc/fonts/fonts.conf NO_AT_BRIDGE=1 SHELL=/bin/bash ELECTRON_ENABLE_LOGGING=1
CODE=/usr/share/codium/codium
# --no-sandbox is for this test only: Chromium's sandbox needs kernel features OrientOS lacks (tools/vscodium/README.md).
FLAGS="--no-sandbox --disable-gpu --ozone-platform=wayland --disable-workspace-trust --skip-welcome --skip-release-notes --disable-telemetry"
up() { busybox cut -d' ' -f1 /proc/uptime; }
cd /home/dev/proj
git init -q && git add a.txt && git -c user.name=dev -c user.email=dev@example.org commit -qm init && echo "VSC git ok"
# through a file: console.log right before process.exit() is lost on the console
for probe in pty env; do
    ELECTRON_RUN_AS_NODE=1 $CODE /etc/vsc-$probe.js > /tmp/vsc-$probe.log 2>&1
    busybox cat /tmp/vsc-$probe.log
done
WAYLAND_DISPLAY=/tmp/no-server busybox timeout 20 $CODE $FLAGS --user-data-dir=/tmp/vsc-negative /home/dev/proj > /tmp/neg.log 2>&1
echo "VSC negative done"
echo "VSC start up=$(up) $(busybox grep MemAvailable /proc/meminfo)"
$CODE $FLAGS /home/dev/proj > /tmp/vs.log 2>&1 &
APID=$!
i=0
while [ $i -lt 240 ]; do
    busybox sleep 1
    i=$((i + 1))
    busybox kill -0 $APID 2>/dev/null || { echo "VSC gone"; break; }
    echo "VSC file=[$(busybox tr '\n' '|' < a.txt)] up=$(up) $(busybox grep MemAvailable /proc/meminfo)"
    busybox grep -q saved a.txt && break
done
busybox sleep 5
echo "VSC shell-env errors=$(busybox grep -rl 'resolve your shell environment' /home/dev/.config/VSCodium/logs /tmp/vs.log 2>/dev/null | busybox wc -l)"
busybox tail -n 20 /tmp/vs.log
