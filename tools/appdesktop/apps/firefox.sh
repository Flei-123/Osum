export HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 MOZ_ENABLE_WAYLAND=1 GDK_BACKEND=wayland
export MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1
export MOZ_CRASHREPORTER_DISABLE=1 FONTCONFIG_FILE=/etc/fonts/fonts.conf
mkdir /root
mkdir /tmp/p
mkdir /tmp/p/chrome
cat /usr/share/xfx/user.js > /tmp/p/user.js
cat /usr/share/xfx/userChrome.css > /tmp/p/chrome/userChrome.css
wayd /tmp/wayland-0 2000000000 0 > /tmp/wayd.log 2>&1 &
sleep 3
/usr/lib/firefox/firefox --no-remote --profile /tmp/p about:blank > /tmp/app.log 2>&1 &
