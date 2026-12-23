export HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 XDG_SESSION_TYPE=wayland NO_AT_BRIDGE=1
export FONTCONFIG_FILE=/etc/fonts/fonts.conf SHELL=/bin/sh
mkdir /root
mkdir /tmp/proj
echo hello > /tmp/proj/a.txt
wayd /tmp/wayland-0 2000000000 0 > /tmp/wayd.log 2>&1 &
sleep 3
# --no-sandbox is for this probe only (tools/vscodium/README.md)
/usr/share/codium/codium --no-sandbox --disable-gpu --ozone-platform=wayland --disable-workspace-trust --skip-welcome --skip-release-notes --disable-telemetry /tmp/proj > /tmp/app.log 2>&1 &
