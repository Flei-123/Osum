echo "FXA start"
# empty in the counter-proof run: without the server the bundle must stay silent
@PULSED@
sleep 1
# the device path: root asks xfx, which starts wayd and Firefox as the session owner (uid 1000)
setsess 1000
echo "FXA begin xfx start"
xfx start
/alsa/mixwatch @WATCH_S@
echo "FXA watch rc=$?"
sleep @SETTLE_S@
busybox grep -a -e FXA -e cubeb -e Scudo -e "xfx:" /var/log/xfx.log
echo FX-END
