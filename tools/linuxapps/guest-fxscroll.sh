export HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 MOZ_ENABLE_WAYLAND=1 GDK_BACKEND=wayland GTK_CSD=0 MOZ_GTK_TITLEBAR_DECORATION=system MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 MOZ_CRASHREPORTER_DISABLE=1 FONTCONFIG_FILE=/etc/fonts/fonts.conf
mkdir -p /tmp/p
cat /usr/share/xfx/user.js > /tmp/p/user.js
echo 'user_pref("browser.dom.window.dump.enabled", true);' >> /tmp/p/user.js
mkdir -p /tmp/p/chrome
echo 'notification-message[value="sandbox-content-disabled"] { display: none !important; }' > /tmp/p/chrome/userChrome.css
echo 'user_pref("browser.startup.homepage_override.mstone", "ignore");' >> /tmp/p/user.js
[ -n "${FXS_WLDEBUG:-}" ] && export WAYLAND_DEBUG=1
echo "FXS launch"
/usr/lib/firefox/firefox --no-remote --profile /tmp/p file:///etc/long.html > /tmp/fx3.log 2>&1 &
cpu_line() {
    read c cu cn cs ci cw cq csq cst _ < /proc/stat
    line="user=$((cu+cn)) sys=$((cs+cq+csq)) idle=$((ci+cw))"
    for p in $(pidof firefox wayd); do line="$line $(cut -d' ' -f1,2,14,15 /proc/$p/stat 2>/dev/null | tr ' ' ':')"; done
    echo "$line"
}
( while true; do echo "FXS wheel=$(grep -ac '^FXWHEEL ' /tmp/fx3.log) scroll=$(grep -a '^FXSCROLL ' /tmp/fx3.log | tail -n 1) size=$(grep -a '^FXSIZE \|^FXRESIZE ' /tmp/fx3.log | tail -n 1) load=$(grep -ac '^FXLOAD ' /tmp/fx3.log) cpu $(cpu_line)"; sleep 2; done ) &
waited=0
until [ "$(grep -ac '^FXKEY F9' /tmp/fx3.log)" -ge 1 ] || [ "$waited" -ge "${FXS_TAIL:-400}" ]; do sleep 2; waited=$((waited + 2)); done
echo "FXS events:"
grep -a '^FX[A-Z]* ' /tmp/fx3.log | head -${FXS_EVENTS:-3000}
echo "FXS wayland:"
grep -a "wl_subcompositor\|wl_subsurface\|create_buffer\|xdg_toplevel#[0-9]*\.configure\|xdg_surface#[0-9]*\.\(configure\|ack\)" /tmp/fx3.log | head -${FXS_WLLINES:-60} | cut -c1-200
echo "FXS lm:"
busybox cat /tmp/fxlm.txt 2>/dev/null
echo FX-END
