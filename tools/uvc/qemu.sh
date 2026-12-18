#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/uvc/qemu.sh -- gate "uvcqemu": the UVC class driver against a synthetic camera (usbredir gadget, tools/usbredir/uvcmodel.py).
#   bash tools/uvc/qemu.sh [case...]    cases: ok bigpayload widen errbit dropper unplug nodev hpcam hpfat hpslow surface surfacehb ircombo second hpbig v4l2 v4l2second v4l2unplug v4l2errbit v4l2drop v4l2big
#
# MEASURES: class 0E binding without a test word, PROBE/COMMIT sequence accepted by the camera model (0 violations),
#   smallest sufficient isoc alt setting chosen (alt 2, 512 bytes), the endpoint context the guest built matches that setting
#   (the camera model reads it through the QEMU monitor, tools/usbredir/xhcictx.py, and stops sending otherwise), one complete
#   160x120 YUY2 frame assembled from isoc IN packets: byte count and FNV-1a hash equal the camera's frame; unplug detaches.
#   The bind cases boot with `uvcstream uvcgrab=1`: one stream start through the V4L2 layer, one frame, stop (the bind itself never streams).
# CONTROL RUNS: payload larger than the endpoint (refused), ERR bit on every frame, dropped packets (no frame, bounded
#   wait), no device (no uvc line).
#   v4l2 cases (boot word uvcstream, kernel/init/bootv4l2.fi drives the V4L2 ioctl layer): QUERYCAP/ENUM_FMT/
#   ENUM_FRAMESIZES, 60 frames in a row from the continuous isoc ring (bit-exact hash, sequence without gaps), poll
#   empty -> readable, S_FMT to MJPEG and to a smaller YUYV frame while the device stays open, contract errors
#   (bad index, REQBUFS/S_FMT while streaming, wrong ioctl size), unplug during a stream (ENODEV + error poll mask).
#   second / v4l2second: the camera sits on a SECOND xHCI (r1440; the Surface camera hangs on the PCH controller, the
#   Thunderbolt one is primary). A keyboard on the first controller keeps it primary; the camera is served by the secondary
#   window and the stream runs through the window selection.
#   ircombo: a second function (IR sensor, Y8 only) next to a working camera gets its own state `noformat`, not `busy`.
#   Counter-proofs: ERR bit / dropped packets deliver no frame, payload above the endpoint refuses STREAMON (ENOSPC).
# DOES NOT MEASURE: real silicon; QEMU 7.2 has no usb-camera, the gadget is the camera.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
. tools/lib/firnenv.sh
. tools/lib/pidkill.sh
export FIRNLIB="$HERE/lib"
CASES="${*:-ok bigpayload widen errbit dropper unplug nodev hpcam hpfat hpslow surface surfacehb ircombo second hpbig v4l2 v4l2second v4l2unplug v4l2errbit v4l2drop v4l2big}"
T=$(mktemp -d)
trap 'osum_kill_children $$; [ -n "${UVCQEMU_KEEP:-}" ] && cp "$T"/*.klar "$T"/*.gadget "$T"/*.qerr "$UVCQEMU_KEEP"/ 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null || { echo "uvcqemu: skipped, no qemu"; exit 0; }
# UVCQEMU_KERNEL=<image>: run the cases against a prebuilt kernel (counter-proof on an older tree)
if [ -n "${UVCQEMU_KERNEL:-}" ]; then
    cp "$UVCQEMU_KERNEL" "$T/k.img"
else
    ./tools/build-kernel.sh "$T/k.img" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; exit 1; }
fi
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
EXPECT_BYTES=38400
EXPECT_HASH=$(python3 -I -c "import sys; sys.path.insert(0,'tools/usbredir'); import uvcmodel; print('%x' % uvcmodel.frame_hash())")
model_hash() { python3 -I -c "import sys; sys.path.insert(0,'tools/usbredir'); import uvcmodel; print('%x' % uvcmodel.frame_hash($1, $2))"; }
HASH_YUYV=$EXPECT_HASH
HASH_MJPEG=$(model_hash 2 1)
HASH_SMALL=$(model_hash 1 2)
RESULT_RE='usb: uvc (frame: .* payload=[0-9]+|failed: [0-9]+)'

run_case() {
    local name=$1 mode=ok words="uvcstream uvcgrab=1" result="$RESULT_RE" profile=uvc
    local xhcis="-device qemu-xhci,id=x0" redir_bus="" ir_dev="" ir_chardev=""
    case "$name" in
        hpcam) mode=hp; profile=uvc-hp;
            result='usb: uvc (frame: .* payload=[0-9]+|failed: [0-9]+|bind: .* step=[1-6] )' ;;
        hpfat) mode=hpfat; profile=uvc-hpfat;
            result='usb: uvc (frame: .* payload=[0-9]+|failed: [0-9]+|bind: .* step=[1-6] )' ;;
        hpslow) mode=hpslow; profile=uvc-hpfat;
            result='usb: uvc (frame: .* payload=[0-9]+|failed: [0-9]+|bind: .* step=[1-6] )' ;;
        surface) mode=uvc15; profile=uvc-surface;
            result='usb: uvc (frame: .* payload=[0-9]+|failed: [0-9]+|bind: .* step=[1-6] )' ;;
        surfacehb) mode=surfacehb; profile=uvc-surfacehb;
            result='usb: uvc (frame: .* payload=[0-9]+|failed: [0-9]+|bind: .* step=[1-6] )' ;;
        hpbig) mode=hpbig; profile=uvc-hpbig; result='usb: uvc (frame: .* payload=[0-9]+|failed: [0-9]+|bind: .* step=[1-6] )' ;;
        bigpayload|widen) mode=$name ;;
        errbit|dropper) mode=$name; words="uvcstream uvcgrab=1 uvcspins=3000" ;;
        ircombo) ir_dev="-device usb-redir,chardev=r1"; ir_chardev="-chardev socket,id=r1,path=$T/$name.sock2,server=on,wait=off" ;;
        second) xhcis="-device qemu-xhci,id=x0 -device qemu-xhci,id=x1 -device usb-kbd,bus=x0.0 -device usb-mouse,bus=x0.0"
            redir_bus=",bus=x1.0" ;;
        v4l2second) words="uvcstream"; result='v4l2: t31 '
            xhcis="-device qemu-xhci,id=x0 -device qemu-xhci,id=x1 -device usb-kbd,bus=x0.0 -device usb-mouse,bus=x0.0"
            redir_bus=",bus=x1.0" ;;
        v4l2) words="uvcstream"; result='v4l2: t31 ' ;;
        v4l2unplug) words="uvcstream uvcunplug=1"; result='v4l2: t14 ' ;;
        v4l2errbit) mode=errbit; words="uvcstream uvcspins=3000"; result='v4l2: t31 ' ;;
        v4l2drop) mode=dropper; words="uvcstream uvcspins=3000"; result='v4l2: t31 ' ;;
        v4l2big) mode=bigpayload; words="uvcstream uvcspins=3000"; result='v4l2: t31 ' ;;
    esac
    : > "$T/$name.trig"
    [ "$name" = nodev ] || python3 -I tools/usbredir/usbdev.py --sock "$T/$name.sock" --profile "$profile" --uvc "$mode" \
        --speed 2 --trigger "$T/$name.trig" --unplug "$T/$name.unplug" --log "$T/$name.gadget" --max-secs 100 \
        --qemu-monitor "$T/$name.mon" &
    # second camera (IR sensor, Y8 only) next to the first one: it must get its own state, not `busy`
    [ -n "$ir_dev" ] && python3 -I tools/usbredir/usbdev.py --sock "$T/$name.sock2" --profile uvc-ir --uvc ok \
        --speed 2 --trigger "$T/$name.trig" --log "$T/$name.gadget2" --max-secs 100 &
    local dev="-device usb-redir,chardev=r0$redir_bus"
    [ "$name" = nodev ] && dev=""
    timeout 110 qemu-system-x86_64 -accel $ACC -kernel "$T/k.img" -m 512 \
        -append "osum nokbd nosched noproc nofs noring3 usb usbpoll usbhold $words" \
        -serial "file:$T/$name.txt" -display none -nic none -no-reboot -S \
        -monitor "unix:$T/$name.mon,server,nowait" $xhcis \
        -chardev "socket,id=r0,path=$T/$name.sock,server=on,wait=off" $dev $ir_chardev $ir_dev \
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
    for _ in $(seq 1 90); do
        grep -aEq "$result" "$T/$name.txt" 2>/dev/null && break
        # the stream is up: pull the camera while frames are still coming
        [ "$name" = v4l2unplug ] && grep -aq 'v4l2: t12 ' "$T/$name.txt" 2>/dev/null && [ ! -e "$T/$name.unplug" ] && : > "$T/$name.unplug"
        sleep 1
    done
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

# v4l2 lines: "v4l2: t<step> <a> <b> <c hex>", steps documented in tools/uvc/README.md
v4l2_common() {
    chk "$1" 'v4l2: t1 0 0 0x0 *$' "open /dev/video0 state"
    chk "$1" "v4l2: t6 ${2:-4} 0 0x0 *\$" "contract errors: bad index, REQBUFS and S_FMT while streaming, wrong ioctl size"
    nochk "$1" 'EXCEPTION|panic' "no exception"
}
v4l2_formats() {
    chk "$1" 'v4l2: t2 0 2214592513 0x4000001 *$' "QUERYCAP: capture + streaming + device caps"
    chk "$1" 'v4l2: t3 2 1448695129 0x47504a4d *$' "ENUM_FMT: YUYV then MJPEG"
    chk "$1" 'v4l2: t4 2 160 0x50 *$' "ENUM_FRAMESIZES of YUYV: 160x120 and 80x60"
}
for c in $CASES; do
    case "$c" in v4l2*) continue ;; esac
    echo "== $c"
    case "$c" in
    ok|unplug)
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=512" "frame bytes and hash equal the camera frame"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations"
        gadget "$c" 'uvc stream start alt=2' "smallest sufficient alt setting (2) selected"
        gadget "$c" 'uvc probe fmt=1 frame=1' "PROBE asked for format 1 frame 1"
        chk "$c" 'usb: uvc isoc: cfgcc=1 lastcc=[0-9]+ badcc=(0|15) epst=1 q=[0-9]+ ev=[1-9][0-9]* bytes=[1-9][0-9]* under=[0-9]+ miss=0 err=0 ' "isoc diagnosis line: endpoint configured and running, no TD error (ring underrun 15 is the idle-rate pump, see README limits)"
        nochk "$c" 'EXCEPTION|panic' "no exception"
        ;;
    esac
    case "$c" in
    unplug) chk "$c" 'usb: uvc detached' "unplug: driver detached" ;;
    bigpayload) chk "$c" 'usb: uvc failed: 6' "payload above the endpoint is refused (bandwidth)"
        nochk "$c" 'usb: uvc frame' "no frame from a refused stream" ;;
    widen)
        # Armed setting 2 (512 B) carries the descriptor need; PROBE asks 1024 B: the driver must move up to setting 3.
        # Old kernels fail with why=6 (bandwidth) at bind time.
        chk "$c" 'usb: uvc bind: id=.* step=7 why=0 .* alt=2 wmax=0x200' "bind record: setting 2 armed from the descriptor numbers"
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=1024" "frame arrives at the payload the device asked for"
        gadget "$c" 'uvc stream start alt=3' "setting 3 carries the PROBE answer"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations"
        nochk "$c" 'usb: uvc failed: 6' "no bandwidth refusal"
        nochk "$c" 'EXCEPTION|panic' "no exception" ;;
    errbit) chk "$c" 'usb: uvc failed: ' "ERR-flagged frames are not delivered"
        nochk "$c" 'usb: uvc frame' "no frame with ERR bit" ;;
    dropper) chk "$c" 'usb: uvc failed: 9' "dropped packets: bounded wait, no frame"
        chk "$c" 'usb: uvc isoc: cfgcc=1 .* epst=1 .* rej=[1-9]' "isoc diagnosis line: the refused frames are counted"
        nochk "$c" 'usb: uvc frame' "no frame assembled across drops" ;;
    nodev) nochk "$c" 'usb: uvc' "no device: no uvc line" ;;
    hpcam)
        # HP-like camera: IAD in front of the VC interface, six alt settings; the bind record shows the whole configuration
        chk "$c" 'usb: uvc bind: id=0x5c8 pid=0x80b step=7 why=0 cfg=286/286 alts=6 alt=2 wmax=0x100' "bind record: 286 byte configuration, 6 settings, alt 2 armed"
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=256" "frame bytes and hash equal the camera frame"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations"
        gadget "$c" 'uvc stream start alt=2' "smallest sufficient alt setting (2) selected"
        nochk "$c" 'EXCEPTION|panic' "no exception" ;;
    hpfat)
        # HP-like over-asking camera (r1376): PROBE wants 3072 B, the armed largest setting carries 1024 B; the driver
        # commits the computed YUY2 need (1024 B floor) instead of refusing. Old kernels fail with 6 (bandwidth).
        chk "$c" 'usb: uvc bind: id=0x5c8 pid=0x80b step=7 why=0 cfg=286/286 alts=6 alt=6 wmax=0x400' "bind record: largest setting (6) armed"
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=1024" "frame bytes and hash equal the camera frame at the computed payload"
        gadget "$c" 'uvc commit payload=1024' "COMMIT carries the computed payload, not the device answer"
        gadget "$c" 'uvc stream start alt=6' "setting 6 carries the computed payload"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations"
        nochk "$c" 'EXCEPTION|panic' "no exception" ;;
    hpslow)
        # hpfat whose SET_INTERFACE answer arrives after 1 s, past the 400 ms default control wait (real HP bind failed
        # ~409 ms after arming). Old kernels fail with 7 (SET_INTERFACE).
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=1024" "frame arrives although SET_INTERFACE answers late"
        nochk "$c" 'usb: uvc failed: 7' "no SET_INTERFACE failure"
        gadget "$c" 'uvc stream start alt=6' "setting 6 streams after the late answer"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations"
        nochk "$c" 'EXCEPTION|panic' "no exception" ;;
    surface)
        # UVC 1.5 camera like the Surface Laptop 4 (045e:0990): it STALLs a SET_CUR(PROBE) that is not 48 bytes long.
        # Old kernels always sent 26 bytes and fail with 4 (PROBE).
        chk "$c" 'usb: uvc bind: id=0x45e pid=0x990 step=7 why=0 ' "bind record: Surface-like camera bound"
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=256" "frame bytes and hash equal the camera frame"
        nochk "$c" 'usb: uvc failed: 4' "no PROBE failure"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations (48 byte PROBE/COMMIT)"
        nochk "$c" 'EXCEPTION|panic' "no exception" ;;
    surfacehb)
        # The Surface camera as measured on the device: high-bandwidth setting 0x1350 (3 x 848 bytes per microframe) armed,
        # PROBE answers 2392 bytes, a larger setting 0x1400 exists. The device ends with why=9 (timeout) when the endpoint
        # context stays at 0x1400; the camera model reads the context the guest built (tools/usbredir/xhcictx.py) and stops
        # sending packets when it does not match the setting that streams.
        chk "$c" 'usb: uvc bind: id=0x45e pid=0x990 step=7 why=0 cfg=254/254 alts=4 alt=3 wmax=0x1350' "bind record: high-bandwidth setting armed (a larger setting 0x1400 exists)"
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=2392" "frame bytes and hash equal the camera frame at 2392 byte payload"
        chk "$c" 'usb: uvc isoc: cfgcc=1 lastcc=[0-9]+ badcc=(0|15) epst=1 ' "isoc diagnosis line: high-bandwidth endpoint configured and running"
        gadget "$c" 'uvc stream start alt=3' "setting 3 (0x1350) streams"
        gadget "$c" 'uvc endpoint context matches alt 3 (max packet 848, burst 2)' "endpoint context re-announced for the setting that streams, not the largest one (the Surface failure)"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations"
        nochk "$c" 'EXCEPTION|panic' "no exception" ;;
    ircombo)
        # Camera 1 (YUY2 + MJPEG) and camera 2 (IR sensor, Y8 only): the IR function has no usable format and says so (step 5),
        # it neither takes the camera slot nor reports `busy` for the camera that does stream.
        chk "$c" 'usb: uvc bind: id=0x46d pid=0x825 step=7 why=0 ' "camera 1 armed"
        chk "$c" 'usb: uvc bind: id=0x5c8 pid=0x396 step=5 why=0 ' "IR camera: no usable format (own clean state)"
        nochk "$c" 'pid=0x396 step=1 ' "IR camera is not reported busy"
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=512" "camera 1 streams while the IR function is bound"
        gadget "$c" 'uvc violations=0' "camera 1 model saw 0 protocol violations"
        nochk "$c" 'EXCEPTION|panic' "no exception" ;;
    second)
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=512" "frame bytes and hash equal the camera frame"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations"
        nochk "$c" 'EXCEPTION|panic' "no exception" ;;
    hpbig)
        # 637 byte configuration (13 extension units), all alt settings behind the 512 byte descriptor buffer.
        chk "$c" 'usb: uvc bind: id=0x5c8 pid=0x80b step=7 why=0 cfg=637/637 alts=6 alt=2 wmax=0x100' "bind record: whole 637 byte configuration read"
        chk "$c" "usb: uvc frame: [0-9]+ kind=4 bytes=$EXPECT_BYTES hash=0x$EXPECT_HASH payload=256" "frame bytes and hash equal the camera frame"
        gadget "$c" 'uvc violations=0' "camera model saw 0 protocol violations"
        nochk "$c" 'EXCEPTION|panic' "no exception" ;;
    esac
done
v4l2_stream_ok() {
    v4l2_formats "$1"
    chk "$1" 'v4l2: t7 0 0 0x0 *$' "REQBUFS + QBUF + STREAMON"
    chk "$1" 'v4l2: t8 0 65 0x0 *$' "poll: empty right after STREAMON, readable (POLLIN|POLLRDNORM) with a frame"
    chk "$1" "v4l2: t9 60 59 0x$HASH_YUYV *\$" "60 frames in a row, all bit-exact equal to the camera frame"
    chk "$1" 'v4l2: t10 0 38400 0x0 *$' "no sequence gap, 38400 bytes per frame"
    chk "$1" 'v4l2: t11 0 0 0x0 *$' "STREAMOFF + REQBUFS 0"
    gadget "$1" 'uvc violations=0' "camera model saw 0 protocol violations"
}
v4l2_switch_ok() {
    chk "$1" 'v4l2: t5 0 10485880 0x47504a4d *$' "S_FMT MJPEG 160x120"
    chk "$1" "v4l2: t20 10 9 0x$HASH_MJPEG *\$" "10 MJPEG frames, bit-exact"
    chk "$1" 'v4l2: t21 0 3000 0x0 *$' "MJPEG: no sequence gap, 3000 bytes"
    chk "$1" 'v4l2: t5 0 5242940 0x56595559 *$' "S_FMT YUYV 80x60"
    chk "$1" "v4l2: t30 10 9 0x$HASH_SMALL *\$" "10 YUYV 80x60 frames, bit-exact"
    chk "$1" 'v4l2: t31 0 9600 0x0 *$' "80x60: no sequence gap, 9600 bytes"
    gadget "$1" 'uvc stream start alt=2' "format switches reselect the smallest sufficient alt setting"
}
v4l2_dead() {
    chk "$1" 'v4l2: t9 0 0 0x0 *$' "$2"
}
for c in $CASES; do
    case "$c" in v4l2|v4l2second|v4l2unplug|v4l2errbit|v4l2drop|v4l2big) ;; *) continue ;; esac
    echo "== $c"
    if [ "$c" = v4l2big ]; then v4l2_common "$c" 3; else v4l2_common "$c"; fi
    case "$c" in
    v4l2|v4l2second) v4l2_stream_ok "$c"; v4l2_switch_ok "$c" ;;
    v4l2unplug)
        v4l2_stream_ok "$c"
        chk "$c" 'v4l2: t12 0 0 0x3 *$' "stream up again with 3 frames before the unplug"
        chk "$c" 'v4l2: t13 19 24 0x0 *$' "unplug: DQBUF ENODEV, poll POLLERR|POLLHUP"
        chk "$c" 'v4l2: t14 0 0 0x0 *$' "unplug: /dev/video0 gone, descriptor closes cleanly" ;;
    v4l2errbit) v4l2_dead "$c" "ERR bit on every frame: no frame delivered"
        chk "$c" 'v4l2: t20 0 0 0x0 *$' "no MJPEG frame either" ;;
    v4l2drop) v4l2_dead "$c" "dropped packets: no frame assembled across drops" ;;
    v4l2big)
        chk "$c" 'v4l2: t7 28 0 0x0 *$' "payload above the endpoint: STREAMON fails with ENOSPC"
        v4l2_dead "$c" "refused stream delivers no frame"
        nochk "$c" 'v4l2: t20 ' "the MJPEG stream is refused as well" ;;
    esac
done
echo "uvcqemu: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
