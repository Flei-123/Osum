#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
W=$(mktemp -d)
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

for t in qemu-system-x86_64 ip python3 gcc; do
    command -v "$t" >/dev/null 2>&1 || { echo "BRIDGEBG: skipped, $t missing"; exit 0; }
done

NS=bbg-$$
V0=l0-$$
V1=lh1
QPORT=$(( 21000 + ($$ % 300) * 2 ))
BPORT=$(( QPORT + 1 ))
OSUM_IP=10.9.0.2
HOST_IP=10.9.0.1
WATCHDOG_S=30
BG_SLEEP_S=30
MAX_RETURN_S=3
RUN_S=${BRIDGEBG_RUN_S:-90}
PEER=""
BRPID=""

cleanup() {
    [ -n "$PEER" ] && kill "$PEER" 2>/dev/null
    [ -n "$BRPID" ] && kill "$BRPID" 2>/dev/null
    pkill -f "qemu-system-x86_64.*$W" 2>/dev/null
    ip netns del "$NS" 2>/dev/null
    ip link del "$V0" 2>/dev/null
    rm -rf "$W"
}
trap cleanup EXIT

echo "== 1. build =="
BRIDGE_PROGS="sh ls cat echo chmod jsig jarvisctl sleep" bash tools/bridge/build.sh "$W" 0 >"$W/build.txt" 2>&1 || {
    echo "the build failed"; tail -5 "$W/build.txt"; exit 1; }
python3 tools/hwnet/mkcerts.py "$W/certs" jarvis.test >"$W/certs.txt" 2>&1 || {
    echo "mkcerts failed"; exit 1; }
cp "$W/certs/ca.pem" "$W/roots.pem"
printf 'nameserver %s\n' "$HOST_IP" > "$W/resolv.conf"
printf '/bin/sleep %s >/dev/null 2>&1 &\n' "$BG_SLEEP_S" > "$W/bg.sh"
cat > "$W/permissions.conf" <<CONF
transport       = https
servername      = jarvis.test
path            = /bridge/wire
roots           = /etc/ssl/roots.pem
watchdog        = $WATCHDOG_S
commands        = yes
command_allowed = /bin/sh
command_timeout = 400
read            = /var/jarvis/
write           = /var/jarvis/
list            = /var/jarvis/
screenshot      = no
sysinfo         = yes
input           = no
max_output      = 65536
max_file        = 262144
log             = /var/log/jarvisd.log
work_file       = /var/jarvis/output.txt
permit_file     = /var/jarvis/screenshot-permit
CONF
SPEC="/bin/ /proc/ /dev/ /etc/ /etc/ssl/ /etc/jarvis/ /var/ /var/log/ /var/jarvis/"
for p in sh ls cat echo chmod jsig jarvisctl sleep; do SPEC="$SPEC /bin/$p=$W/$p.elf"; done
SPEC="$SPEC /var/jarvis/bg.sh=$W/bg.sh /bin/jarvisd=$W/jarvisd.elf /etc/jarvis/permissions.conf=$W/permissions.conf"
SPEC="$SPEC /etc/ssl/roots.pem=$W/roots.pem /etc/resolv.conf=$W/resolv.conf"
bash tools/mkfsfi/mkfs.sh build "$W/probe.img" 16384 $SPEC >"$W/mkfs.txt" 2>&1 || {
    echo "mkfs failed"; tail -4 "$W/mkfs.txt"; exit 1; }
ok "kernel, programs and certificates are built"

echo "== 2. wire =="
gcc -O2 -o "$W/bridge" tools/net/bridge.c 2>"$W/gcc.txt" || { echo "bridge.c does not build"; exit 1; }
ip netns add "$NS" 2>/dev/null || { echo "BRIDGEBG: skipped, no network namespaces"; exit 0; }
ip link add "$V0" type veth peer name "$V1"
ip link set "$V1" netns "$NS"
ip netns exec "$NS" ip addr add $HOST_IP/24 dev "$V1"
ip netns exec "$NS" ip link set "$V1" up
ip netns exec "$NS" ip link set lo up
ip link set "$V0" up
ethtool -K "$V0" tx off rx off tso off gso off gro off >/dev/null 2>&1
ip netns exec "$NS" ethtool -K "$V1" tx off rx off tso off gso off gro off >/dev/null 2>&1
"$W/bridge" "$V0" "$BPORT" "$QPORT" 2>"$W/br.log" & BRPID=$!
sleep 0.5

: > "$W/peer.log"; rm -f "$W/stall"
ip netns exec "$NS" python3 tools/bridgerecon/fakebridge.py \
    --cert "$W/certs/good.pem" --key "$W/certs/good.key" \
    --bind "$HOST_IP" --log "$W/peer.log" --stall "$W/stall" \
    --job "/bin/sh /var/jarvis/bg.sh" >"$W/peer.out" 2>&1 & PEER=$!
for i in $(seq 1 20); do grep -q READY "$W/peer.log" && break; sleep 0.25; done

echo "== 3. background job with full redirect =="
cp "$W/probe.img" "$W/live.img"
timeout $((RUN_S + 60)) qemu-system-x86_64 -kernel "$W/k.mb" -m 256 \
    -append "osum vfs nokbd nosched nofs noring3 gfx nocursor nic nip=$OSUM_IP/24 ngw=$HOST_IP nsvc=0 nwait=0 script=jarvisd" \
    -serial "file:$W/serial.txt" -display none -no-reboot \
    -drive "file=$W/live.img,format=raw,if=ide,index=0" \
    -netdev "socket,id=n0,udp=127.0.0.1:$BPORT,localaddr=127.0.0.1:$QPORT" \
    -device e1000,netdev=n0,mac=52:54:00:cc:dd:ee -vga std \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >"$W/q.log" 2>&1 &
QPID=$!
for i in $(seq 1 $RUN_S); do
    grep -q '^DONE\|DONE ' "$W/peer.log" && break
    sleep 1
done
sleep 3
kill $QPID 2>/dev/null; wait $QPID 2>/dev/null

grep -aq 'supervisor started' "$W/serial.txt" && ok "the supervisor started" || bad "no supervisor"
grep -q 'ANSWER welcome' "$W/peer.log" && ok "the device signed in" || bad "the device never signed in"
grep -q 'DONE 1 ok' "$W/peer.log" && ok "the job succeeded" || bad "the job did not succeed"
grep -q 'JOB-SENT' "$W/peer.log" && ok "the command was handed out" || bad "the command was never handed out"
t_sent=$(awk '/JOB-SENT/{print $1; exit}' "$W/peer.log")
t_done=$(awk '/DONE/{print $1; exit}' "$W/peer.log")
if [ -n "$t_sent" ] && [ -n "$t_done" ]; then
    d=$(python3 -c "print(int(float('$t_done')-float('$t_sent')))")
    [ "$d" -lt "$MAX_RETURN_S" ] && ok "the command returned after $d s (< $MAX_RETURN_S s)" || bad "the command took $d s (want < $MAX_RETURN_S s)"
else
    bad "no result for the background command"
fi
echo
echo "BRIDGEBG: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
