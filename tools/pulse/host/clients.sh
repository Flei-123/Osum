# Runs inside the sandbox of tools/pulse/host.sh: start the server, then every client command.
cd /io
# Debian links these through update-alternatives, which the unpacked tree does not run (mpv needs them).
export LD_LIBRARY_PATH=/usr/lib/x86_64-linux-gnu/blas:/usr/lib/x86_64-linux-gnu/lapack
RAW="--raw --format=s16le --rate=48000 --channels=2"
step() {
    name=$1; shift
    begin=$(date +%s)
    # -k: SDL turns SIGTERM into a quit event, so a hung SDL program only dies on SIGKILL.
    timeout -k 5 40 "$@" > /tmp/$name.out 2>&1
    echo "STEP $name rc=$? s=$(($(date +%s) - begin))"
    head -40 /tmp/$name.out | sed "s/^/OUT $name: /"
}
step noserver pacat $RAW t440.raw
./pulsed > /tmp/pulsed.out 2>&1 &
server=$!
sleep 0.3
step info pactl info
step sinks pactl list sinks
step sources pactl list short sources
step pacat pacat $RAW --latency-msec=60 t440.raw
start=$(date +%s%N)
step timed pacat $RAW t1500.raw
echo "TIMED ms=$(( ($(date +%s%N) - start) / 1000000 ))"
step float pacat --raw --format=float32le --rate=44100 --channels=1 t1000.raw
step s24 pacat --raw --format=s24le --rate=32000 --channels=2 t2000.raw
step aplay aplay -q t660.wav
step mpv mpv --no-config --ao=pulse --vo=null --msg-level=all=warn,ao=v t880.wav
step sdl ./sdlplay 550
pacat $RAW t330.raw > /tmp/vol.out 2>&1 &
vol=$!
sleep 1
step inputs pactl list sink-inputs
id=$(pactl list short sink-inputs | head -1 | cut -f1)
step setvol pactl set-sink-input-volume "$id" 50%
step setmute pactl set-sink-input-mute "$id" 1
step getvol pactl list sink-inputs
step sinkvol pactl set-sink-volume @DEFAULT_SINK@ 40%
step clients pactl list clients
kill $vol
wait $vol
timeout 1 parec --raw --format=s16le --rate=16000 --channels=1 > rec.raw 2> /tmp/rec.out
echo "STEP record rc=$? bytes=$(wc -c < rec.raw)"
head -5 /tmp/rec.out | sed "s/^/OUT record: /"
step after pactl list short sink-inputs
kill -0 $server && echo "SERVER alive"
kill $server
sed "s/^/SERVER: /" /tmp/pulsed.out | head -20
