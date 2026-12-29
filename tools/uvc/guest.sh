#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/uvc/guest.sh -- gate "v4l2guest": /dev/video0 on the real syscall path (open, ioctl copy-in/out, mmap, poll),
# driven by the native tool kernel/user/camsnap.fi against the usbredir camera model (tools/usbredir/uvcmodel.py).
#   bash tools/uvc/guest.sh
# MEASURES: second open EBUSY, wrong ioctl size ENOTTY, non-blocking DQBUF EAGAIN, poll empty then woken by a frame,
#   mmap beyond the buffer refused, DQBUF after STREAMOFF refused; 60 YUYV frames with bit-exact hash and no sequence
#   gap, 10 MJPEG frames, 10 frames of the smaller YUYV size (format switch between runs), last frame saved to a file.
#   A desktop reader (uid 1000, poll() + non-blocking DQBUF, 20..50 ms naps, a busy child so the idle loop never runs)
#   gets 30 bit-exact frames: the isoc ring must be refilled by the completion interrupt, not by the reader or idle.
# DOES NOT MEASURE: real silicon, ring depth at 125 us microframes (QEMU's model sends one packet per millisecond).
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
. tools/lib/firnenv.sh
. tools/lib/pidkill.sh
export FIRNLIB="$HERE/lib"
T=$(mktemp -d)
trap 'osum_kill_children $$; [ -n "${V4L2GUEST_KEEP:-}" ] && cp "$T"/*.txt "$T"/*.gadget "$T"/*.qerr "$V4L2GUEST_KEEP"/ 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null || { echo "v4l2guest: skipped, no qemu"; exit 0; }
model_hash() { python3 -I -c "import sys; sys.path.insert(0,'tools/usbredir'); import uvcmodel; print('%x' % uvcmodel.frame_hash($1, $2))"; }
H_YUYV=$(model_hash 1 1); H_MJPEG=$(model_hash 2 1); H_SMALL=$(model_hash 1 2)

./tools/build-kernel.sh "$T/k.mb" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; exit 1; }
as --64 -o "$T/crt.o" kernel/user/crt.s
SPEC="/bin/ /dev/ /proc/ /system/ /tmp/"
for p in sh cat camsnap; do
    "$FIRNC" "kernel/user/$p.fi" -o "$T/$p.o" > "$T/$p.err" 2>&1 || { bad "$p does not build"; head -5 "$T/$p.err"; exit 1; }
    ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$T/$p.elf" "$T/crt.o" "$T/$p.o" 2> "$T/$p.lderr" || { bad "ld $p"; exit 1; }
    strip --strip-all "$T/$p.elf"
    SPEC="$SPEC /bin/$p=$T/$p.elf"
done
bash tools/mkfsfi/mkfs.sh build "$T/disk.img" 4096 $SPEC > "$T/mkfs.txt" 2>&1 && ok "OFS disk with sh, cat, camsnap" || { bad "mkfs"; exit 1; }

ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
SCRIPT='camsnap test;camsnap 60 default 0 0 /tmp/a.bin;camsnap 10 mjpeg 160 120 /tmp/b.bin;camsnap 10 yuyv 80 60 /tmp/c.bin;camsnap desktop 30 default 160 120;cat /proc/usb;echo UVCEND;exit'
: > "$T/g.trig"
python3 -I tools/usbredir/usbdev.py --sock "$T/g.sock" --profile uvc --uvc ok --speed 2 --trigger "$T/g.trig" \
    --unplug "$T/g.unplug" --log "$T/g.gadget" --max-secs 150 --qemu-monitor "$T/g.mon" &
timeout 200 qemu-system-x86_64 -accel $ACC -kernel "$T/k.mb" -m 512 \
    -append "osum vfs nokbd nosched noproc nofs noring3 usb usbpoll script=$SCRIPT" \
    -serial "file:$T/g.txt" -display none -nic none -no-reboot -S \
    -monitor "unix:$T/g.mon,server,nowait" -device qemu-xhci,id=x0 \
    -chardev "socket,id=r0,path=$T/g.sock,server=on,wait=off" -device usb-redir,chardev=r0 \
    -drive "file=$T/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>"$T/g.qerr" &
QP=$!
bash tools/work/waitfor.sh -t 20 -i 1 file "$T/g.mon" >/dev/null 2>&1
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
" "$T/g.mon"
for _ in $(seq 1 150); do
    grep -aq "^UVCEND" "$T/g.txt" 2>/dev/null && break
    kill -0 "$QP" 2>/dev/null || break
    sleep 1
done
sleep 1
kill "$QP" 2>/dev/null
wait 2>/dev/null
tr -cd '\11\12\15\40-\176' < "$T/g.txt" > "$T/g.klar"

chk() { grep -aEq -- "$1" "$T/g.klar" && ok "$2" || bad "$2 (missing: $1)"; }
nochk() { grep -aEq -- "$1" "$T/g.klar" && bad "$2 (found: $1)" || ok "$2"; }
for t in second_open bad_ioctl_sz dqbuf_nonblock poll_empty poll_wake bad_mmap after_off; do
    chk "camsnap: test  $t PASS" "contract: $t"
done
chk "camsnap: format 56595559 160 120 38400" "default format is YUYV 160x120"
chk "camsnap: done  60 59 0 38400 $H_YUYV" "60 frames through mmap: all bit-exact equal to the camera frame, no sequence gap"
chk "camsnap: saved 38400" "last YUYV frame written to a file"
chk "camsnap: format 47504a4d 160 120 3000" "S_FMT MJPEG 160x120"
chk "camsnap: done  10 9 0 3000 $H_MJPEG" "10 MJPEG frames bit-exact"
chk "camsnap: saved 3000" "MJPEG frame written to a file"
chk "camsnap: format 56595559 80 60 9600" "S_FMT YUYV 80x60"
chk "camsnap: done  10 9 0 9600 $H_SMALL" "10 small YUYV frames bit-exact"
chk "camsnap: done  30 29 0 38400 $H_YUYV" "desktop app (uid 1000, poll + non-blocking DQBUF, naps, busy CPU): 30 bit-exact frames"
nochk "camsnap: error" "no tool error"
nochk 'EXCEPTION|panic' "no kernel exception"
grep -aq 'uvc violations=0' "$T/g.gadget" && ok "camera model saw 0 protocol violations" || bad "camera model violations"
echo "v4l2guest: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
