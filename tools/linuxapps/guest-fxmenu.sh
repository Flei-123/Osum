echo "FX start"
export HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 MOZ_ENABLE_WAYLAND=1 GDK_BACKEND=wayland MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 MOZ_CRASHREPORTER_DISABLE=1 FONTCONFIG_FILE=/etc/fonts/fonts.conf
mkdir -p /tmp/p
echo 'user_pref("gfx.webrender.software", true);' > /tmp/p/user.js
echo 'user_pref("browser.shell.checkDefaultBrowser", false);' >> /tmp/p/user.js
echo 'user_pref("browser.dom.window.dump.enabled", true);' >> /tmp/p/user.js
echo 'user_pref("datareporting.policy.dataSubmissionEnabled", false);' >> /tmp/p/user.js
echo 'user_pref("browser.startup.homepage_override.mstone", "ignore");' >> /tmp/p/user.js
cat > /tmp/menu.html <<'HTML'
<html><body style="margin:0;background:#fff"><script>
dump('FXLOAD menu\n');
</script></body></html>
HTML
/usr/lib/firefox/firefox --no-remote --profile /tmp/p file:///tmp/menu.html 2>&1
