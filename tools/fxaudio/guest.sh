echo "FXA start"
export HOME=/root XDG_RUNTIME_DIR=/tmp MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 MOZ_CRASHREPORTER_DISABLE=1
export MOZ_LOG=cubeb:5,AutoplayPolicy:5,AudioChannel:4,MediaTrackGraph:4 MOZ_LOG_FILE=/tmp/mozlog
mkdir -p /tmp/p
echo 'user_pref("gfx.webrender.software", true);' > /tmp/p/user.js
echo 'user_pref("media.autoplay.default", 0);' >> /tmp/p/user.js
echo 'user_pref("media.autoplay.blocking_policy", 0);' >> /tmp/p/user.js
echo 'user_pref("media.block-autoplay-until-in-foreground", false);' >> /tmp/p/user.js
echo "FXA begin firefox --headless WebAudio page"
/usr/bin/firefox --headless --profile /tmp/p 'data:text/html,<script>var c=new AudioContext();var o=c.createOscillator();var g=c.createGain();g.gain.value=0.5;o.connect(g);g.connect(c.destination);o.start()</script>' &
FXPID=$!
echo "FXA firefox pid=$FXPID"
/alsa/mixwatch ${FXA_WATCH_S:-150}
echo "FXA watch rc=$?"
ls /tmp/mozlog* 2>/dev/null
for f in /tmp/mozlog*; do echo "FXA log $f"; head -c 2500 $f; done
kill $FXPID
sleep 2
echo FX-END
