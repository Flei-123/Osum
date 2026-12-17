#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/bridgehang/run.sh -- a hanging command must never silence the helper (QEMU, fake bridge).
#
#   bash tools/bridgehang/run.sh        (heavy: one QEMU guest, ~2 min)
#
# Jobs handed out one by one to a real jarvisd (command_timeout = 20 s):
#   1 /bin/sleep 600                     blocks forever
#   2 /bin/fetch ... /slow               blocked in a network read; the server trickles 1 byte / 5 s,
#                                        so fetch's per-read timeout never fires
#   3 /bin/fetch -t 12 ... /slow         ends by itself through the total transfer limit
#   4 /bin/echo helper-still-answers     the helper must still take work afterwards
# Checks: heartbeat (`alive`) keeps coming while a command hangs, jobs 1+2 are killed at the limit
# (exit 124), job 3 reports "timed out", job 4 runs, one session, no supervisor kill.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
W=$(mktemp -d)
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

for t in qemu-system-x86_64 ip python3 gcc; do
    command -v "$t" >/dev/null 2>&1 || { echo "BRIDGEHANG: skipped, $t missing"; exit 0; }
done

NS=bhang-$$
V0=h0-$$
V1=hh1
QPORT=$(( 21000 + ($$ % 300) * 2 ))
BPORT=$(( QPORT + 1 ))
OSUM_IP=10.9.0.2
HOST_IP=10.9.0.1
WATCHDOG_S=30
COMMAND_TIMEOUT_S=20
FETCH_LIMIT_S=12
RUN_S=${BRIDGEHANG_RUN_S:-170}
KILL_SLACK_S=15
PEER=""
BRPID=""
SLOW=""

cleanup() {
    [ -n "${BRIDGEHANG_KEEP:-}" ] && cp "$W"/serial.txt "$W"/peer.log "$BRIDGEHANG_KEEP/" 2>/dev/null
    [ -n "$PEER" ] && kill "$PEER" 2>/dev/null
    [ -n "$SLOW" ] && kill "$SLOW" 2>/dev/null
    [ -n "$BRPID" ] && kill "$BRPID" 2>/dev/null
    pkill -f "qemu-system-x86_64.*$W" 2>/dev/null
    ip netns del "$NS" 2>/dev/null
    ip link del "$V0" 2>/dev/null
    rm -rf "$W"
}
trap cleanup EXIT

# Log helpers (peer.log lines: "<epoch> JOB-SENT <id>", "<epoch> DONE <id> <status>", "<epoch> RESULT <text>").
# alive_during LOG ID: heartbeat requests between the hand-out and the result of job ID.
alive_during() {
    awk -v id="$2" '$2 == "JOB-SENT" && $3 == id {on = 1; next}
                    $2 == "DONE" && $3 == id {on = 0}
                    on && $2 == "REQ" && $3 == "alive" {n++}
                    END {print n + 0}' "$1"
}
# result_of LOG ID: the text the helper sent back for job ID.
result_of() {
    awk -v id="$2" '$2 == "DONE" && $3 == id {take = 1; next}
                    take && $2 == "RESULT" {sub(/^[^ ]+ RESULT /, ""); print; exit}' "$1"
}
# seconds_between LOG ID: hand-out to result.
seconds_between() {
    awk -v id="$2" '$2 == "JOB-SENT" && $3 == id {t0 = $1}
                    $2 == "DONE" && $3 == id {printf "%d", $1 - t0; exit}' "$1"
}

echo "== 1. build =="
BRIDGE_PROGS="sh ls cat echo chmod jsig jarvisctl sleep" bash tools/bridge/build.sh "$W" 0 >"$W/build.txt" 2>&1 || {
    echo "the build failed"; tail -5 "$W/build.txt"; exit 1; }
. tools/lib/firnenv.sh
FIRNLIB="$ROOT/lib" "$FIRNC" -c --profile=app -o "$W/fetch.o" kernel/app/fetch.fi >"$W/fetch-cc.txt" 2>&1 \
    && ld -T kernel/user/user.ld -o "$W/fetch.elf" "$W/fetch.o" 2>"$W/fetch-ld.txt" \
    && strip --strip-all "$W/fetch.elf" || {
    echo "fetch does not build"; head -5 "$W/fetch-cc.txt" "$W/fetch-ld.txt"; exit 1; }
python3 tools/hwnet/mkcerts.py "$W/certs" jarvis.test >"$W/certs.txt" 2>&1 || {
    echo "mkcerts failed"; exit 1; }
cp "$W/certs/ca.pem" "$W/roots.pem"
printf 'nameserver %s\n' "$HOST_IP" > "$W/resolv.conf"
cat > "$W/permissions.conf" <<CONF
transport       = https
servername      = jarvis.test
path            = /bridge/wire
roots           = /etc/ssl/roots.pem
watchdog        = $WATCHDOG_S
commands        = yes
command_allowed = /bin/sleep
command_allowed = /bin/fetch
command_allowed = /bin/echo
command_timeout = $COMMAND_TIMEOUT_S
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
SPEC="$SPEC /bin/fetch=$W/fetch.elf /bin/jarvisd=$W/jarvisd.elf /etc/jarvis/permissions.conf=$W/permissions.conf"
SPEC="$SPEC /etc/ssl/roots.pem=$W/roots.pem /etc/resolv.conf=$W/resolv.conf"
bash tools/mkfsfi/mkfs.sh build "$W/probe.img" 16384 $SPEC >"$W/mkfs.txt" 2>&1 || {
    echo "mkfs failed"; tail -4 "$W/mkfs.txt"; exit 1; }
ok "kernel, programs, fetch and certificates are built"

echo "== 2. wire =="
gcc -O2 -o "$W/bridge" tools/net/bridge.c 2>"$W/gcc.txt" || { echo "bridge.c does not build"; exit 1; }
ip netns add "$NS" 2>/dev/null || { echo "BRIDGEHANG: skipped, no network namespaces"; exit 0; }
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
SLOW_URL="http://$HOST_IP:8080/slow"
ip netns exec "$NS" python3 tools/bridgehang/dribble.py --bind "$HOST_IP" >"$W/slow.out" 2>&1 & SLOW=$!
ip netns exec "$NS" python3 tools/bridgerecon/fakebridge.py \
    --cert "$W/certs/good.pem" --key "$W/certs/good.key" \
    --bind "$HOST_IP" --log "$W/peer.log" --stall "$W/stall" \
    --job "/bin/sleep 600" \
    --job "/bin/fetch -o /var/jarvis/a.bin $SLOW_URL" \
    --job "/bin/fetch -t $FETCH_LIMIT_S -o /var/jarvis/b.bin $SLOW_URL" \
    --job "/bin/echo helper-still-answers" >"$W/peer.out" 2>&1 & PEER=$!
for i in $(seq 1 20); do grep -q READY "$W/peer.log" && break; sleep 0.25; done

echo "== 3. four jobs, two of them hang for good =="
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
    grep -q 'DONE 4 ' "$W/peer.log" && break
    sleep 1
done
sleep 3
kill $QPID 2>/dev/null; wait $QPID 2>/dev/null

LIMIT=$((COMMAND_TIMEOUT_S + KILL_SLACK_S))
for id in 1 2; do
    n=$(alive_during "$W/peer.log" $id)
    [ "$n" -ge 1 ] && ok "job $id: the heartbeat kept coming while the command hung ($n alive words)" \
                   || bad "job $id: no heartbeat during the hanging command"
    r=$(result_of "$W/peer.log" $id)
    case "$r" in "ende 124"*) ok "job $id: killed at the command limit (exit 124)" ;; *) bad "job $id: not killed, result '${r:-none}'" ;; esac
    s=$(seconds_between "$W/peer.log" $id)
    [ -n "$s" ] && [ "$s" -le "$LIMIT" ] && ok "job $id: answered after ${s} s (limit $COMMAND_TIMEOUT_S s)" \
                                          || bad "job $id: answered after '${s:-never}' s, limit $COMMAND_TIMEOUT_S s"
done
r=$(result_of "$W/peer.log" 3)
case "$r" in *"fetch: timed out"*) ok "job 3: fetch ended itself through -t $FETCH_LIMIT_S" ;; *) bad "job 3: no fetch timeout, result '${r:-none}'" ;; esac
r=$(result_of "$W/peer.log" 4)
case "$r" in "ende 0"*"helper-still-answers"*) ok "job 4: the helper still takes work after two hangs" ;; *) bad "job 4: result '${r:-none}'" ;; esac
grep -aq 'worker silent too long' "$W/serial.txt" && bad "the supervisor had to kill the worker" || ok "the supervisor never had to kill the worker"
n=$(grep -c 'ANSWER welcome' "$W/peer.log")
[ "$n" = 1 ] && ok "one session for all four jobs" || bad "$n sessions (want 1)"

echo "== 4. counter-proof: the checks above turn red on a log without heartbeat / kill =="
printf '%s\n' "100 JOB-SENT 1" "101 REQ poll" "200 DONE 1 ok" "200 RESULT ende 0" > "$W/fake.log"
[ "$(alive_during "$W/fake.log" 1)" -ge 1 ] && bad "counter-proof: heartbeat check is not red" || ok "heartbeat check is red without alive words"
case "$(result_of "$W/fake.log" 1)" in "ende 124"*) bad "counter-proof: kill check is not red" ;; *) ok "kill check is red without exit 124" ;; esac
[ "$(seconds_between "$W/fake.log" 1)" -le "$LIMIT" ] && bad "counter-proof: time check is not red" || ok "time check is red for a late answer"

echo
echo "BRIDGEHANG: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
