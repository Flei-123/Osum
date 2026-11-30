export HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 MOZ_ENABLE_WAYLAND=1 GDK_BACKEND=wayland MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 MOZ_CRASHREPORTER_DISABLE=1 FONTCONFIG_FILE=/etc/fonts/fonts.conf MOZ_WEBRENDER=1 EGL_LOG_LEVEL=debug LIBGL_DEBUG=verbose MOZ_LOG=gfx:4,Widget:3 MOZ_LOG_FILE=/tmp/moz.log
mkdir -p /tmp/p
cat > /tmp/p/user.js <<'JS'
user_pref("gfx.webrender.all", true);
user_pref("gfx.webrender.software", false);
user_pref("widget.dmabuf.force-enabled", true);
user_pref("layers.acceleration.force-enabled", true);
user_pref("webgl.force-enabled", true);
user_pref("webgl.enable-debug-renderer-info", true);
user_pref("webgl.sanitize-unmasked-renderer", false);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.dom.window.dump.enabled", true);
user_pref("browser.startup.homepage_override.mstone", "ignore");
JS
cat > /tmp/gl.html <<'HTML'
<html><body><p>gpu probe</p><script>
var gl = document.createElement('canvas').getContext('webgl2') || document.createElement('canvas').getContext('webgl');
var ext = gl && gl.getExtension('WEBGL_debug_renderer_info');
dump('FXGL ' + (gl ? gl.getParameter(ext ? ext.UNMASKED_RENDERER_WEBGL : gl.RENDERER) : 'no-webgl') + '\n');
dump('FXGLV ' + (gl ? gl.getParameter(gl.VERSION) : 'none') + '\n');
</script></body></html>
HTML
echo "FXGPU launch"
/usr/lib/firefox/firefox --no-remote --profile /tmp/p file:///tmp/gl.html > /tmp/fx.log 2>&1 &
sleep ${FXGPU_WAIT:-150}
echo "FXGPU page"
busybox grep -a '^FXGL' /tmp/fx.log
echo "FXGPU moz"
busybox grep -a -i 'webrender\|dmabuf\|egl\|virgl\|compositor\|software' /tmp/moz.log* | busybox head -n 60
echo "FXGPU log"
busybox head -n 30 /tmp/fx.log
echo FX-END
