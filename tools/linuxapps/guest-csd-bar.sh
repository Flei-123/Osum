echo "FX start"
export HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 MOZ_ENABLE_WAYLAND=1 GDK_BACKEND=wayland MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 MOZ_CRASHREPORTER_DISABLE=1 FONTCONFIG_FILE=/etc/fonts/fonts.conf
mkdir -p /tmp/p
echo 'user_pref("gfx.webrender.software", true);' > /tmp/p/user.js
echo 'user_pref("browser.shell.checkDefaultBrowser", false);' >> /tmp/p/user.js
echo 'user_pref("browser.tabs.inTitlebar", 1);' >> /tmp/p/user.js
if [ -n "${CSD_CHROME_CSS:-}" ]; then
    mkdir -p /tmp/p/chrome
    cat "$CSD_CHROME_CSS" > /tmp/p/chrome/userChrome.css
    echo 'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);' >> /tmp/p/user.js
fi
echo "CSD begin firefox window"
/usr/lib/firefox/firefox --no-remote --profile /tmp/p about:blank > /tmp/csd.log 2>&1 &
sleep ${CSD_WAIT:-400}
head -c 1500 /tmp/csd.log
echo FX-END
