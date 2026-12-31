# Guest script: PipeWire daemon without a session manager, a test picture linked by hand into a file.
# Five 320x240 BGRx frames are 1536000 bytes.
export XDG_RUNTIME_DIR=/tmp/pw HOME=/root
mkdir -p /tmp/pw
echo "PW start root=$(readlink /proc/self/root)"
/usr/bin/pipewire > /tmp/pw/daemon.log 2>&1 &
sleep 8
timeout 60 /usr/bin/pw-cli info 0 2>&1 | grep -a 'name\|version\|Error'
GST_DEBUG=2 /usr/bin/gst-launch-1.0 videotestsrc is-live=true ! video/x-raw,format=BGRx,width=320,height=240,framerate=10/1 ! pipewiresink mode=provide client-name=castsrc > /tmp/pw/src.log 2>&1 &
# ports appear when the clients are ready; the start time depends on the load of the host
for t in 1 2 3 4 5 6 7 8 9 10 11 12; do
    out=$(timeout 20 /usr/bin/pw-link -o | grep castsrc | head -1)
    if [ -n "$out" ]; then break; fi
    sleep 10
done
GST_DEBUG=2 /usr/bin/gst-launch-1.0 pipewiresrc client-name=castsink num-buffers=5 ! video/x-raw,format=BGRx,width=320,height=240 ! filesink location=/tmp/pw/frames.raw > /tmp/pw/sink.log 2>&1 &
for t in 1 2 3 4 5 6 7 8 9 10 11 12; do
    in=$(timeout 20 /usr/bin/pw-link -i | grep castsink | head -1)
    if [ -n "$in" ]; then break; fi
    sleep 10
done
echo "PW ports: $out -> $in"
timeout 30 /usr/bin/pw-link "$out" "$in"; echo "PW link rc=$?"
sleep 60
echo "PW frames:"; ls -l /tmp/pw/frames.raw
echo "PW src log:"; tail -12 /tmp/pw/src.log
echo "PW sink log:"; tail -12 /tmp/pw/sink.log
echo "PW nodes:"; timeout 30 /usr/bin/pw-cli ls Node | grep -a 'node.name\|state'
timeout 30 /usr/bin/pw-top -b -n 2 | tail -6
echo "PW daemon:"; grep -a '\[E\]\|\[W\]' /tmp/pw/daemon.log | grep -v 'rtkit\|dbus\|portal\|jack' | head
echo FX-END
