#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/livepicture/run.sh -- live picture of jarvisd: kernel copy (SH_FRAME), H.264, one WebSocket, input on the same line.
#
#   bash tools/livepicture/run.sh        (one QEMU guest, ~1 min after the build)
#   LIVE_BUILD=<dir>   reuse an output directory of tools/bridge/build.sh
#   LIVE_KEEP=<dir>    keep video, logs and pictures
#
# ffmpeg decodes what arrived; the last picture must look like the guest screen that QEMU itself dumps.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
W=$(mktemp -d)
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
for t in qemu-system-x86_64 ip python3 ffmpeg socat; do
    command -v "$t" >/dev/null 2>&1 || { echo "LIVEPICTURE: skipped, $t missing"; exit 0; }
done
NS=live-$$
HOST_IP=10.9.0.1
SECONDS_LIVE=12
QPID=""; PEER=""
cleanup() {
    [ -n "$QPID" ] && kill "$QPID" 2>/dev/null
    [ -n "$PEER" ] && kill "$PEER" 2>/dev/null
    ip netns del "$NS" 2>/dev/null
    [ -n "${LIVE_KEEP:-}" ] && mkdir -p "$LIVE_KEEP" && cp "$W"/{video.h264,packets.txt,peer.log,serial.txt,screen.ppm,last.ppm,packets-t1.txt,packets-t2.txt} "$LIVE_KEEP" 2>/dev/null
    rm -rf "$W"
}
trap cleanup EXIT

BUILD=${LIVE_BUILD:-}
if [ -z "$BUILD" ]; then
    BUILD=$W/b
    bash tools/bridge/build.sh "$BUILD" 0 >"$W/build.txt" 2>&1 || { echo "the build failed"; tail -5 "$W/build.txt"; exit 1; }
fi
python3 tools/hwnet/mkcerts.py "$W/certs" jarvis.test >"$W/certs.txt" 2>&1 || { echo "mkcerts failed"; exit 1; }
printf 'nameserver %s\n' "$HOST_IP" > "$W/resolv.conf"
cat > "$W/permissions.conf" <<CONF
transport     = https
servername    = jarvis.test
path          = /bridge/wire
roots         = /etc/ssl/roots.pem
commands      = no
read          = /var/jarvis/
write         = /var/jarvis/
list          = /var/jarvis/
screenshot    = always
devmode       = yes
sysinfo       = yes
input         = yes
log           = /var/log/jarvisd.log
work_file     = /var/jarvis/output.txt
permit_file   = /var/jarvis/screenshot-permit
CONF
SPEC="/bin/ /proc/ /dev/ /etc/ /etc/ssl/ /etc/jarvis/ /var/ /var/log/ /var/jarvis/"
for p in sh ls cat echo chmod jsig jarvisctl; do SPEC="$SPEC /bin/$p=$BUILD/$p.elf"; done
SPEC="$SPEC /bin/jarvisd=$BUILD/jarvisd.elf /etc/jarvis/permissions.conf=$W/permissions.conf"
SPEC="$SPEC /etc/ssl/roots.pem=$W/certs/ca.pem /etc/resolv.conf=$W/resolv.conf"
bash tools/mkfsfi/mkfs.sh build "$W/live.img" 16384 $SPEC >"$W/mkfs.txt" 2>&1 || { echo "mkfs failed"; tail -4 "$W/mkfs.txt"; exit 1; }

# keylog: the typed letters reach the console and so keep the picture changing.
# The guest reaches the server through QEMU's user network inside a namespace of its own.
ip netns add "$NS" 2>/dev/null || { echo "LIVEPICTURE: skipped, no network namespaces"; exit 0; }
ip -n "$NS" link set lo up
ip -n "$NS" addr add "$HOST_IP/32" dev lo
: > "$W/peer.log"
LIVE_OUT=$W LIVE_SECONDS=$SECONDS_LIVE ip netns exec "$NS" python3 tools/livepicture/sink.py \
    --cert "$W/certs/good.pem" --key "$W/certs/good.key" --bind "$HOST_IP" --log "$W/peer.log" --stall "$W/stall" \
    --job-kind stream --job "evil.example /x 30 4000" --job "jarvis.test /osum-stream?token=t0 30 4000" >"$W/peer.out" 2>&1 & PEER=$!
ACC=(); [ -w /dev/kvm ] && ACC=(-accel kvm -cpu host)
ip netns exec "$NS" timeout 200 qemu-system-x86_64 "${ACC[@]}" -smp 4 -kernel "$BUILD/k.mb" -m 512 \
    -append "osum vfs nokbd keylog smpfrueh gfx fbres=1280x800 nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0 script=jarvisd -v -t 60000;exit" \
    -serial "file:$W/serial.txt" -display none -no-reboot -monitor "unix:$W/mon,server,nowait" \
    -drive "file=$W/live.img,format=raw,if=ide,index=0" \
    -netdev user,id=n0 -device e1000,netdev=n0 -vga std \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >"$W/q.log" 2>&1 & QPID=$!
for i in $(seq 1 120); do grep -q '^[0-9.]* UPGRADE' "$W/peer.log" && break; sleep 0.5; done
grep -q ' UPGRADE /osum-stream?token=t0 host=jarvis.test' "$W/peer.log" && ok "the device opened the WebSocket" || { bad "no WebSocket"; tail -12 "$W/serial.txt" "$W/peer.log"; }
sleep $((SECONDS_LIVE - 2))
echo "screendump $W/screen.ppm" | socat -t10 - "unix-connect:$W/mon" >/dev/null 2>&1
for i in $(seq 1 60); do grep -q 'STREAM-END t2' "$W/peer.log" && break; sleep 0.5; done
kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null

grep -q 'RESULT the picture may only go to the domain' "$W/peer.log" && ok "a foreign host is refused" || bad "a foreign host was not refused"
awk '/ STREAM-ERROR/ {broken=1} / STREAM-END$/ {ended=!broken; exit} END {exit !ended}' "$W/peer.log" && ok "stop ends the stream cleanly" || bad "the stream did not end cleanly"
# Without encoder threads the restart checks prove nothing: a stream process that leaves threads behind is the case.
grep -aq 'stream: connected, encoder workers=[1-9]' "$W/serial.txt" && ok "the encoder runs on several threads" || bad "no encoder threads in the guest"
python3 -I tools/livepicture/judge.py "$W" > "$W/judge.txt" 2>&1
while IFS= read -r line; do case "$line" in "OK "*) ok "${line#OK }" ;; *) bad "${line#BAD }" ;; esac; done < "$W/judge.txt"
grep -a 'stream: frames=' "$W/serial.txt" | head -2 | sed 's/^/        /'
echo "LIVEPICTURE: $pass passed, $fail failed"
[ "$fail" = 0 ]
