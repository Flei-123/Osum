#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/crashreport/run.sh -- automatic crash report upload (crashd + fetch -p + tools/crashsrv).
#
#   /root/jarvis/bin/heavy bash tools/crashreport/run.sh
#
# A  forced kernel panic, then the next boot runs `crashd --once`: the local test collector stores the report
#    (kind panic, device hash, backtrace), the image logs it as sent and a further pass sends nothing again.
# B  no consent, nothing sent: auto=false, no auto= line at all (nobody was asked yet), no /etc/crashd.conf.
# C  no network on the boot after the panic -> upload fails and stays queued; the next boot with network delivers it.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh
TMPD=$(mktemp -d)
SRVPID=""
cleanup() { [ -n "$SRVPID" ] && kill "$SRVPID" 2>/dev/null; rm -rf "$TMPD"; }
trap cleanup EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
done_exit() { echo "crashreport: $pass/$fail OK/FAIL"; [ "$fail" -eq 0 ]; exit; }
ACCEL=""
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then ACCEL="-accel kvm -cpu host"; fi
PORT=$(( 17100 + ($$ % 400) ))

echo "== 1. build =="
K0=${CRASHREPORT_KERNEL:-}
if [ -z "$K0" ]; then
    bash tools/build-kernel.sh "$TMPD/k0.mb" > "$TMPD/build.log" 2>&1 || { bad "kernel build"; tail -5 "$TMPD/build.log"; done_exit; }
    K0="$TMPD/k0.mb"
fi
as --64 -o "$TMPD/crt.o" kernel/user/crt.s || bad "crt.s"
for p in sh ls cat echo krach; do
    q=$p; [ "$p" = krach ] && q=noise
    "$FIRNC" "kernel/user/$q.fi" -o "$TMPD/$p.o" > "$TMPD/e$p" 2>&1 || { bad "$q.fi compile"; head -5 "$TMPD/e$p"; }
    ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$TMPD/$p.elf" "$TMPD/crt.o" "$TMPD/$p.o" 2>/dev/null || bad "$p link"
done
for p in fetch crashd; do
    "$FIRNC" -c --profile=app -o "$TMPD/$p.o" "kernel/app/$p.fi" > "$TMPD/e$p" 2>&1 || { bad "$p.fi compile"; head -5 "$TMPD/e$p"; done_exit; }
    ld -T kernel/user/user.ld -o "$TMPD/$p.elf" "$TMPD/$p.o" 2>/dev/null && strip --strip-all "$TMPD/$p.elf" || bad "$p link"
done
ok "kernel and programs built"

SPEC="/bin/"
for p in sh ls cat echo krach fetch crashd; do SPEC="$SPEC /bin/$p=$TMPD/$p.elf"; done
URL="http://10.0.2.2:$PORT/crash"
mkimg() { # <tag> <auto value, empty = no auto= line>
    { [ -n "$2" ] && printf 'auto=%s\n' "$2"; printf 'url=%s\n' "$URL"; } > "$TMPD/$1.conf"
    bash tools/mkfsfi/mkfs.sh build "$TMPD/$1.img" 16384 $SPEC /etc/ "/etc/crashd.conf=$TMPD/$1.conf" \
        /proc/ /dev/ /mnt/ /var/ /var/crash/ > "$TMPD/mkfs-$1.txt" 2>&1 || bad "$1 mkfs"
}
boot() { # <tag> <run> <net: 1|0> <boot words>
    local net=() words="osum nokbd vfs $4"
    [ "$3" = 1 ] && net=(-netdev user,id=n0 -device e1000,netdev=n0)
    timeout 120 qemu-system-x86_64 $ACCEL -kernel "$K0" -m 256 -append "$words" -serial "file:$TMPD/$1-$2.ser" \
        -display none -no-reboot -drive "file=$TMPD/$1.img,format=raw,if=none,id=nv" -device nvme,drive=nv,serial=crep \
        "${net[@]}" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
}
PANIC="krach script=krach kern;exit"
UPLOAD="nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0 script=crashd --once;exit"
received() { find "$TMPD/srv" -name meta.json 2>/dev/null | wc -l; }
posts() { [ -f "$TMPD/srv/index.jsonl" ] && wc -l < "$TMPD/srv/index.jsonl" || echo 0; }

python3 -I tools/crashsrv/crashsrv.py --bind 127.0.0.1 --port "$PORT" --root "$TMPD/srv" 2> "$TMPD/srv.log" & SRVPID=$!
sleep 1

echo "== A. panic, next boot uploads =="
mkimg a true
boot a 1 0 "$PANIC"
grep -aq 'crash: report .* written' "$TMPD/a-1.ser" && ok "A panic report written to /var/crash" || bad "A no report written"
boot a 2 1 "$UPLOAD"
grep -aq 'crashd: sent ' "$TMPD/a-2.ser" && ok "A crashd: sent" || bad "A crashd did not send: $(grep -a 'crashd\|fetch:' "$TMPD/a-2.ser" | head -4 | tr '\n' ' ')"
[ "$(received)" = 1 ] && ok "A collector stored one signature" || bad "A collector has $(received) signatures"
meta=$(find "$TMPD/srv" -name meta.json | head -1)
rep=$(find "$TMPD/srv" -name last.txt | head -1)
[ -n "$meta" ] && grep -q '"kind": "panic"' "$meta" && ok "A kind panic" || bad "A kind not panic"
[ -n "$rep" ] && grep -qE '^device: [0-9a-f]{32}$' "$rep" && ok "A device hash present" || bad "A device hash missing"
[ -n "$rep" ] && grep -aq 'OSUM CRASH REPORT' "$rep" && ok "A report body present" || bad "A report body missing"
[ -n "$rep" ] && grep -aqE "^build: .+" "$rep" && ok "A build line from the report version" || bad "A build line missing"
[ -n "$rep" ] && ! grep -aqiE "token|password|secret" "$rep" && ok "A no token/password/secret lines" || bad "A upload missing or holds private words"
boot a 3 1 "$UPLOAD"
[ "$(posts)" = 1 ] && ok "A second pass sends nothing again" || bad "A collector got $(posts) posts"

echo "== B. no consent =="
silent() { # <tag> <auto value> <what>
    mkimg "$1" "$2"
    boot "$1" 1 0 "$PANIC"
    boot "$1" 2 1 "$UPLOAD"
    grep -aq 'crashd: disabled' "$TMPD/$1-2.ser" && ok "B $3: crashd: disabled" || bad "B $3: no disabled line"
    [ "$(posts)" = 1 ] && ok "B $3: nothing sent" || bad "B $3: collector got $(posts) posts"
}
silent b false "switch off"
silent n "" "never asked"

echo "== C. no network, delivered later =="
mkimg c true
boot c 1 0 "$PANIC"
boot c 2 0 "nsvc=0 nwait=0 script=crashd --once;exit"
grep -aq 'crashd: failed ' "$TMPD/c-2.ser" && ok "C offline: upload failed, kept" || bad "C no failed line: $(grep -a 'crashd' "$TMPD/c-2.ser" | head -3 | tr '\n' ' ')"
[ "$(posts)" = 1 ] && ok "C nothing arrived offline" || bad "C collector got $(posts) posts"
boot c 3 1 "$UPLOAD"
grep -aq 'crashd: sent ' "$TMPD/c-3.ser" && ok "C online: sent later" || bad "C not sent later"
[ "$(posts)" = 2 ] && ok "C collector got the late report" || bad "C collector has $(posts) posts"
[ "$(received)" = 1 ] && ok "C same panic deduplicated into one signature" || bad "C signatures: $(received)"
if [ -n "${CRASHREPORT_OUT:-}" ]; then mkdir -p "$CRASHREPORT_OUT"; cp "$TMPD"/*.ser "$TMPD/srv.log" "$CRASHREPORT_OUT/" 2>/dev/null; fi
done_exit
