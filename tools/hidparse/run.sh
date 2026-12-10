#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/hidparse/run.sh -- gate "hidparse": generic HID report parser against synthetic USB mice (usbredir gadget).
#   bash tools/hidparse/run.sh [case...]      cases: rid16 12bit nowheel boot composite rid12 mouse16 hires unifying gaming noboot lightspeed, optional suffix _ls (low speed) _hub (behind a hub) _def (no hidgen word) _nousb and _nurboot (counter-proofs)
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
. tools/lib/firnenv.sh
. tools/lib/pidkill.sh
export FIRNLIB="$HERE/lib"
CASES="${*:-rid16 12bit nowheel boot composite rid12 mouse16 hires unifying gaming rid16_ls 12bit_ls boot_ls rid16_hub boot_hub_ls rid16_nousb noboot lightspeed noboot_def lightspeed_def rid16_def noboot_nurboot lightspeed_nurboot}"
T=$(mktemp -d)
trap 'for f in "$T"/*.gpid "$T"/*.qpid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; done; osum_kill_children $$; [ -n "${HIDPARSE_KEEP:-}" ] && cp "$T"/*.klar "$T"/*.gadget "$T"/*.qerr "$HIDPARSE_KEEP"/ 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
echo "== offline"
off=$(python3 -I tools/hidparse/offline.py)
echo "$off"
pass=$((pass + $(grep -c '^  OK' <<<"$off")))
fail=$((fail + $(grep -c '^  FAIL' <<<"$off")))
command -v qemu-system-x86_64 >/dev/null || { echo "hidparse: skipped, no qemu"; exit 0; }
KERNEL=${HIDPARSE_KERNEL:-$T/k.img}
bash tools/sync/build.sh "$T/bin" 0 sh sleep echo cat > "$T/b.txt" 2>&1 || { tail "$T/b.txt"; exit 1; }
[ -n "${HIDPARSE_KERNEL:-}" ] || ./tools/build-kernel.sh "$KERNEL" --stufe 0 > "$T/k.txt" 2>&1 || { tail "$T/k.txt"; exit 1; }
printf 'echo ==START==\nsleep %s\ncat /proc/hiddesc\ncat /proc/inputdiag\ncat /proc/uevent\necho ==END==\n' "${HIDPARSE_SLEEP:-14}" > "$T/s.sh"
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 8000 /bin/ /t/ /etc/ /proc/ \
    /bin/sh="$T/bin/sh.elf" /bin/sleep="$T/bin/sleep.elf" /bin/echo="$T/bin/echo.elf" /bin/cat="$T/bin/cat.elf" \
    /t/s.sh="$T/s.sh" >/dev/null 2>&1
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm

run_case() {
    local name=$1
    local base=${name%%_*}
    local words="usb usbpoll hidgen inputdiag"
    local speed=2
    local attach="-device usb-redir,chardev=r0"
    case "_${name}_" in *_nousb_*) words="nousb hidgen inputdiag" ;; esac
    case "_${name}_" in *_def_*) words="usb usbpoll inputdiag" ;; esac
    case "_${name}_" in *_nurboot_*) words="usb usbpoll nurboot inputdiag" ;; esac
    case "_${name}_" in *_ls_*) speed=0 ;; esac
    case "_${name}_" in *_hub_*) attach="-device usb-hub,bus=x0.0,port=1,id=h0 -device usb-redir,chardev=r0,bus=x0.0,port=1.2" ;; esac
    rm -f "$T/$name".*
    cp "$T/d.img" "$T/$name.img"
    : > "$T/$name.trig"
    python3 -I tools/usbredir/usbdev.py --sock "$T/$name.sock" --profile "hid-$base" --speed $speed --trigger "$T/$name.trig" \
        --log "$T/$name.gadget" --max-secs 120 &
    echo $! > "$T/$name.gpid"
    timeout 150 qemu-system-x86_64 -accel $ACC -kernel "$KERNEL" -m 256 \
        -append "osum nokbd nosched vfs noring3 $words nic nip=169.254.10.1/16 nsvc=0 nwait=0 script=sh /t/s.sh;exit" \
        -serial "file:$T/$name.txt" -display none -nic none -no-reboot -pidfile "$T/$name.qpid" -S \
        -monitor "unix:$T/$name.mon,server,nowait" \
        -drive "file=$T/$name.img,format=raw,if=ide,index=0" \
        -device qemu-xhci,id=x0 \
        -chardev "socket,id=r0,path=$T/$name.sock,server=on,wait=off" $attach \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>"$T/$name.qerr" &
    local qp=$!
    bash tools/work/waitfor.sh -t 20 -i 1 file "$T/$name.mon" >/dev/null 2>&1
    bash tools/work/waitfor.sh -t 20 -i 1 log "$T/$name.gadget" 'device_connect' >/dev/null 2>&1
    sleep 1
    python3 -I -c "
import socket, sys, time
for _ in range(100):
    s = socket.socket(socket.AF_UNIX)
    try:
        s.connect(sys.argv[1])
        break
    except OSError:
        s.close()
        time.sleep(0.2)
time.sleep(0.3)
s.sendall(b'cont\\n')
time.sleep(0.5)
" "$T/$name.mon"
    bash tools/work/waitfor.sh -t 140 -i 2 log "$T/$name.txt" '==END==' >/dev/null 2>&1
    kill "$qp" 2>/dev/null
    kill "$(cat "$T/$name.gpid")" 2>/dev/null
    wait 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$T/$name.txt" > "$T/$name.klar"
}

for c in $CASES; do
    run_case "$c" &
done
wait
for c in $CASES; do
    echo "== $c"
    out=$(python3 -I tools/hidparse/check.py "${c%%_*}" "$T/$c.klar" "$c")
    echo "$out"
    pass=$((pass + $(grep -c '^  OK' <<<"$out")))
    fail=$((fail + $(grep -c '^  FAIL' <<<"$out")))
done
echo "hidparse: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
