echo "FXV start"
export HOME=/root XDG_RUNTIME_DIR=/tmp MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 MOZ_CRASHREPORTER_DISABLE=1
# FFmpegRuntimeLinker logs which libavcodec it loaded (or why not)
export MOZ_LOG=FFmpegRuntimeLinker:5,PlatformDecoderModule:4
mkdir -p /tmp/p
echo 'user_pref("gfx.webrender.software", true);' > /tmp/p/user.js
echo 'user_pref("browser.dom.window.dump.enabled", true);' >> /tmp/p/user.js
echo 'user_pref("media.autoplay.default", 0);' >> /tmp/p/user.js
cat > /tmp/fxv.html <<'HTML'
<video id="v" src="file:///tmp/v.mp4" muted></video>
<script>
var v = document.getElementById("v"), t0 = 0;
function say(s) { dump("FXV " + s + "\n"); }
v.onloadedmetadata = function () { say("meta " + v.videoWidth + "x" + v.videoHeight + " dur=" + v.duration); };
v.onerror = function () { say("error code=" + (v.error ? v.error.code : 0) + " msg=" + (v.error ? v.error.message : "")); };
v.onplaying = function () { t0 = performance.now(); say("playing"); };
v.onended = function () {
    var q = v.getVideoPlaybackQuality();
    say("ended frames=" + q.totalVideoFrames + " dropped=" + q.droppedVideoFrames + " ms=" + Math.round(performance.now() - t0));
};
v.play().catch(function (e) { say("playfail " + e); });
setInterval(function () { say("tick t=" + v.currentTime.toFixed(2) + " frames=" + v.getVideoPlaybackQuality().totalVideoFrames); }, 3000);
</script>
HTML
/usr/bin/firefox --headless --no-remote --profile /tmp/p file:///tmp/fxv.html > /tmp/fxv.log 2>&1 &
FXPID=$!
i=0
while [ $i -lt @WATCH_S@ ]; do
    sleep 2
    i=$((i + 2))
    grep -q -e 'FXV ended' -e 'FXV error' -e 'FXV playfail' /tmp/fxv.log && break
done
grep -e FXV -e FFmpegRuntimeLinker /tmp/fxv.log | head -60
kill $FXPID
sleep 2
echo FX-END
