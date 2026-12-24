#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/certuscursor/run.sh -- the pointer shape in Certus (CSS cursor + defaults reach the OS pointer).
#
#   /root/jarvis/bin/heavy bash tools/certuscursor/run.sh
#
# Starts the real Certus on a page with a link, a text field and six CSS cursor blocks, moves the pointer over
# them (tools/certuscursor/drive.txt) and demands the `wm: form=` serial lines of tools/certuscursor/check.py.
# COUNTER-PROOF: the same run with the kernel word `noshapes` (arrow everywhere) must fail every region.
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
SRVPID=""
cleanup() { [ -n "$SRVPID" ] && kill "$SRVPID" 2>/dev/null; [ -n "${CERTUSCURSOR_KEEP:-}" ] && cp -r "$TMPD" "$CERTUSCURSOR_KEEP" 2>/dev/null; rm -rf "$TMPD"; }
trap cleanup EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "CERTUSCURSOR: qemu missing"; exit 1; }
CERTUS_ELF=$(bash tools/lib/extprog.sh certus)
[ -s "$CERTUS_ELF" ] || { echo "CERTUSCURSOR: no Certus ELF (build failed or no Certus tree)"; exit 1; }

mkdir -p "$TMPD/www"
cp tools/certuscursor/page.htm "$TMPD/www/p.htm"
PORT=$(python3 -I -c "import socket;s=socket.socket();s.bind(('0.0.0.0',0));print(s.getsockname()[1]);s.close()")
( cd "$TMPD/www" && exec python3 -I -m http.server "$PORT" --bind 0.0.0.0 >/dev/null 2>&1 ) &
SRVPID=$!
sleep 1
printf '/bin/apprights load\n/bin/apprights set certus net\n/bin/open http://10.0.2.2:%s/p.htm\n' "$PORT" > "$TMPD/vuihost.script"

run() { # run <name> <extra kernel words>
    local nm=$1; shift
    bash tools/alltag/build.sh "$TMPD/$nm" kbd=yes uitrace=yes lang=en "accel=$OSUM_QEMU_ACCEL" \
        "waitfor=vuihost: run /bin/open rc=0" bloecke=163840 \
        "extra=osum vfs bus nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0 wighalt=120 wigapp=/bin/vuihost $*" \
        "progs=open vuihost sh echo theme apprights" \
        xdir=/proc xdir=/dev xdir=/etc xdir=/apps xdir=/apps/certus.osp \
        "xfile=/apps/certus.osp/start=$CERTUS_ELF@0755" "xfile=/apps/certus.osp/INFO=pakete/certus/INFO" \
        "xfile=/etc/vuihost.script=$TMPD/vuihost.script" "xfile=/etc/wallpaper=assets/wallpaper-sea.jpg" \
        "xfile=/etc/handlers.conf=etc/handlers.conf" \
        "qemu=-netdev user,id=n0 -device e1000,netdev=n0,mac=52:54:00:0a:0b:0c" \
        warten=25 "drive=tools/certuscursor/drive.txt" > "$TMPD/$nm.log" 2>&1
}

fail=0
echo "== shapes on =="
run fix
python3 -I tools/certuscursor/check.py "$TMPD/fix/serial.txt" shapes || fail=1
echo "== counter-proof: noshapes (arrow everywhere) =="
run old noshapes
python3 -I tools/certuscursor/check.py "$TMPD/old/serial.txt" arrow || fail=1
exit $fail
