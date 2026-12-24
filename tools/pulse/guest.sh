export HOME=/root XDG_RUNTIME_DIR=/tmp TERM=xterm LANG=C PATH=/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p /tmp /root
# Debian links these through update-alternatives, which the unpacked tree does not run (mpv needs them).
export LD_LIBRARY_PATH=/usr/lib/x86_64-linux-gnu/blas:/usr/lib/x86_64-linux-gnu/lapack
P=/opt/pulse
RAW="--raw --format=s16le --rate=48000 --channels=2"
# step NAME command...: one marker line with the exit status, output below it
step() {
    name=$1; shift
    timeout ${STEP_TMO:-120} "$@" > /tmp/$name.out 2>&1
    echo "PULSE step $name rc=$?"
    head -12 /tmp/$name.out | sed "s/^/PULSE $name: /"
}
echo "PULSE guest start"
step noserver pacat $RAW $P/t440.raw
/bin/pulsed > /tmp/pulsed.out 2>&1 &
sleep 1
$P/mixwatch 300 &
watch=$!
step info pactl info
step sinks pactl list sinks short
step pacat pacat $RAW --latency-msec=100 $P/t440.raw
# two clients at once, one of them mono float at another rate
pacat --raw --format=float32le --rate=44100 --channels=1 $P/t1000.raw > /tmp/mix1.out 2>&1 &
first=$!
step mixsecond pacat $RAW $P/t1500.raw
wait $first
echo "PULSE step mixfirst rc=$?"
step s24 pacat --raw --format=s24le --rate=32000 --channels=2 $P/t2000.raw
step aplay aplay -q $P/t660.wav
step mpv mpv --no-config --ao=pulse --vo=null --msg-level=all=warn,ao=v $P/t880.wav
step sdl $P/sdlplay 550
# volume of a running stream: 50 % on PulseAudio's cubic scale is 12 % linear gain in the mixer
pacat $RAW $P/t330.raw > /tmp/vol.out 2>&1 &
vol=$!
sleep 3
step inputs pactl list sink-inputs
id=$(pactl list short sink-inputs | head -1 | cut -f1)
step setvol pactl set-sink-input-volume "$id" 50%
sleep 2
step getvol pactl list sink-inputs
wait $vol
echo "PULSE step volplay rc=$?"
timeout 3 parec --raw --format=s16le --rate=16000 --channels=1 > /tmp/rec.raw 2> /tmp/rec.out
echo "PULSE step record rc=$? bytes=$(wc -c < /tmp/rec.raw)"
head -5 /tmp/rec.out | sed "s/^/PULSE record: /"
step after pactl list short sink-inputs
kill $watch
sed "s/^/PULSE server: /" /tmp/pulsed.out | head -20
echo "PULSE guest end"
echo FX-END
