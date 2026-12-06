#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/uvc/qemu.sh -- gate "uvcqemu": the UVC class driver against a synthetic camera (usbredir gadget, tools/usbredir/uvcmodel.py).
#   bash tools/uvc/qemu.sh [case...]    cases: ok bigpayload errbit dropper unplug nodev
#
# MEASURES: class 0E binding without a test word, PROBE/COMMIT sequence accepted by the camera model (0 violations),
#   smallest sufficient isoc alt setting chosen (alt 2, 512 bytes), one complete 160x120 YUY2 frame assembled from isoc IN
#   packets: byte count and FNV-1a hash equal the camera's frame; unplug detaches.
# CONTROL RUNS: payload larger than the endpoint (refused), ERR bit on every frame, dropped packets (no frame, bounded
#   wait), no device (no uvc line).
# DOES NOT MEASURE: real silicon; QEMU 7.2 has no usb-camera, the gadget is the camera.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
. tools/lib/firnenv.sh
. tools/lib/pidkill.sh
export FIRNLIB="$HERE/lib"
CASES="${*:-ok bigpayload errbit dropper unplug nodev}"
T=$(mktemp -d)
trap 'osum_kill_children $$; [ -n "${UVCQEMU_KEEP:-}" ] && cp "$T"/*.klar "$T"/*.gadget "$T"/*.qerr "$UVCQEMU_KEEP"/ 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null || { echo "uvcqemu: skipped, no qemu"; exit 0; }
./tools/build-kernel.sh "$T/k.img" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; exit 1; }
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
EXPECT_BYTES=38400
EXPECT_HASH=$(python3 -I -c "import sys; sys.path.insert(0,'tools/usbredir'); import uvcmodel; print('%x' % uvcmodel.frame_hash())")
RESULT_RE='usb: uvc (frame: .* payload=[0-9]+|failed: [0-9]+)'

run_case() {
    local name=$1 mode=ok
    case "$name" in bigpayload|errbit|dropper) mode=$name ;; esac
    : > "$T/$name.trig"
    [ "$name" = nodev ] || python3 -I tools/usbredir/usbdev.py --sock "$T/$name.sock" --profile uvc --uvc "$mode" \
        --speed 2 --trigger "$T/$name.trig" --unplug "$T/$name.unplug" --log "$T/$name.gadget" --max-secs 100 &
    local dev="-device usb-redir,chardev=r0"
    [ "$name" = nodev ] && dev=""
    timeout 110 qemu-system-x86_64 -accel $ACC -kernel "$T/k.img" -m 512 \
        -append "osum nokbd nosched noproc nofs noring3 usb usbpoll usbhold" \
        -serial "file:$T/$name.txt" -display none -nic none -no-reboot -S \
        -monitor "unix:$T/$name.mon,server,nowait" -device qemu-xhci,id=x0 \
        -chardev "socket,id=r0,path=$T/$name.sock,server=on,wait=off" $dev \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>"$T/$name.qerr" &
    local qp=$!
    bash tools/work/waitfor.sh -t 20 -i 1 file "$T/$name.mon" >/dev/null 2>&1
    python3 -I -c "
import socket, sys, time
for _ in range(100):
    s = socket.socket(socket.AF_UNIX)
    try:
        s.connect(sys.argv[1]); break
    except OSError:
        s.close(); time.sleep(0.2)
time.sleep(1.0)
s.sendall(b'cont\n')
time.sleep(0.5)
" "$T/$name.mon"
    for _ in $(seq 1 90); do grep -aEq "$RESULT_RE" "$T/$name.txt" 2>/dev/null && break; sleep 1; done
    if [ "$name" = unplug ]; then
        : > "$T/$name.unplug"
        for _ in $(seq 1 30); do grep -aq 'usb: uvc detached' "$T/$name.txt" 2>/dev/null && break; sleep 1; done
    else
        sleep 2
    fi
    kill "$qp" 2>/dev/null
    wait 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$T/$name.txt" > "$T/$name.klar"
}

for c in $CASES; do run_case "$c" & done
wait
chk() { grep -aEq -- "$2" "$T/$1.klar" && ok "$3" || bad "$3 (missing: $2)"; }
nochk() { grep -aEq -- "$2" "$T/$1.klar" && bad "$3 (found: $2)" || ok "$3"; }
gadget() { grep -aq -- "$2" "$T/$1.gadget" && ok "$3" || bad "$3 (gadget log lacks: $2)"; }
for c in $CASES; do
    echo "== $c"
    case "$c" in
    ok|unplug)
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=512" "frame bytes and hash equal the camera frame"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations"
        gadget "$c" 'uvc stream start alt=2' "smallest sufficient alt setting (2) selected"
        gadget "$c" 'uvc probe fmt=1 frame=1' "PROBE asked for format 1 frame 1"
        nochk "$c" 'EXCEPTION|panic' "no exception"
        ;;
    esac
    case "$c" in
    unplug) chk "$c" 'usb: uvc detached' "unplug: driver detached" ;;
    bigpayload) chk "$c" 'usb: uvc failed: 6' "payload above the endpoint is refused (bandwidth)"
        nochk "$c" 'usb: uvc frame' "no frame from a refused stream" ;;
    errbit) chk "$c" 'usb: uvc failed: ' "ERR-flagged frames are not delivered"
        nochk "$c" 'usb: uvc frame' "no frame with ERR bit" ;;
    dropper) chk "$c" 'usb: uvc failed: 9' "dropped packets: bounded wait, no frame"
        nochk "$c" 'usb: uvc frame' "no frame assembled across drops" ;;
    nodev) nochk "$c" 'usb: uvc' "no device: no uvc line" ;;
    esac
done
echo "uvcqemu: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
