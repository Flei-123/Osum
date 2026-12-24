echo "FXA start"
export HOME=/root XDG_RUNTIME_DIR=/tmp MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 MOZ_CRASHREPORTER_DISABLE=1
export MOZ_LOG=cubeb:5,Autoplay:5,AudioChannel:4,MediaTrackGraph:4
mkdir -p /tmp/p
echo 'user_pref("gfx.webrender.software", true);' > /tmp/p/user.js
echo 'user_pref("media.autoplay.default", 0);' >> /tmp/p/user.js
echo 'user_pref("browser.dom.window.dump.enabled", true);' >> /tmp/p/user.js
echo 'user_pref("media.autoplay.blocking_policy", 0);' >> /tmp/p/user.js
echo 'user_pref("media.block-autoplay-until-in-foreground", false);' >> /tmp/p/user.js
# empty in the counter-proof run: without the server the bundle must stay silent
if [ -n "@PULSED@" ]; then
    @PULSED@ > /tmp/pulsed.out 2>&1 &
    sleep 1
fi
echo "FXA begin firefox --headless WebAudio page"
cat > /tmp/fxa.html <<'HTML'
<script>var c=new AudioContext();dump("FXA ctx "+c.state+"\n");c.onstatechange=function(){dump("FXA state "+c.state+"\n")};var o=c.createOscillator();var g=c.createGain();g.gain.value=0.5;o.connect(g);g.connect(c.destination);o.start();setInterval(function(){dump("FXA tick "+c.state+" "+c.currentTime+"\n")},5000)</script>
HTML
/usr/bin/firefox --headless --no-remote --profile /tmp/p file:///tmp/fxa.html &
FXPID=$!
echo "FXA firefox pid=$FXPID"
/alsa/mixwatch @WATCH_S@
echo "FXA watch rc=$?"
kill $FXPID
sleep 2
echo FX-END
