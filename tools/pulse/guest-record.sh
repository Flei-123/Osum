# Second boot of the sound gate: QEMU's wav backend has no input side, so recording needs the "none" backend,
# which delivers silence at the real pace of a microphone.
export HOME=/root XDG_RUNTIME_DIR=/tmp TERM=xterm LANG=C PATH=/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p /tmp /root
/bin/pulsed > /tmp/pulsed.out 2>&1 &
sleep 1
timeout 3 parec --raw --format=s16le --rate=16000 --channels=1 > /tmp/rec.raw 2> /tmp/rec.out
echo "PULSE step record rc=$? bytes=$(wc -c < /tmp/rec.raw)"
head -5 /tmp/rec.out | sed "s/^/PULSE record: /"
sed "s/^/PULSE server: /" /tmp/pulsed.out | head -20
echo FX-END
