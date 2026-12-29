# Guest script: PipeWire daemon without a session manager, a test picture linked by hand into a file.
# Five 320x240 BGRx frames are 1536000 bytes. ORC_CODE=backup: GStreamer's JIT faults on this kernel.
export XDG_RUNTIME_DIR=/tmp/pw HOME=/root ORC_CODE=backup
mkdir -p /tmp/pw
echo "PW start root=$(readlink /proc/self/root)"
/usr/bin/pipewire > /tmp/pw/daemon.log 2>&1 &
sleep 8
timeout 20 /usr/bin/pw-cli info 0 2>&1 | grep -a 'name\|version\|Error'
timeout 120 /usr/bin/gst-launch-1.0 videotestsrc is-live=true ! video/x-raw,format=BGRx,width=320,height=240,framerate=10/1 ! pipewiresink mode=provide client-name=castsrc > /tmp/pw/src.log 2>&1 &
sleep 30
timeout 90 /usr/bin/gst-launch-1.0 pipewiresrc client-name=castsink num-buffers=5 ! video/x-raw,format=BGRx,width=320,height=240 ! filesink location=/tmp/pw/frames.raw > /tmp/pw/sink.log 2>&1 &
sleep 20
out=$(timeout 10 /usr/bin/pw-link -o | grep castsrc | head -1)
in=$(timeout 10 /usr/bin/pw-link -i | grep castsink | head -1)
echo "PW ports: $out -> $in"
timeout 10 /usr/bin/pw-link "$out" "$in"; echo "PW link rc=$?"
sleep 20
echo "PW frames:"; ls -l /tmp/pw/frames.raw
echo "PW src log:"; tail -6 /tmp/pw/src.log
echo "PW sink log:"; tail -8 /tmp/pw/sink.log
echo "PW daemon:"; grep -a '\[E\]\|\[W\]' /tmp/pw/daemon.log | grep -v 'rtkit\|dbus\|portal\|jack' | head
echo FX-END
