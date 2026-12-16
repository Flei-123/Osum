#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/dmabuf.sh -- wayd zwp_linux_dmabuf_v1: a client renders on the host GPU (virgl clear), exports the resource as a
# PRIME fd, wayd imports it, pulls the host pixels (TRANSFER_FROM_HOST) and paints the window. Pixels are checked guest side.
set -u
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
fin() { echo "WL-DMABUF: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }

TMPD=$(mktemp -d)
trap 'kill $QPID $XPID 2>/dev/null; rm -rf "$TMPD"' EXIT
mkdir -p "$TMPD/bin"
WLB=${WLBUILD:-/root/wl-build}
PROGS="sh sleep echo cat ls wayd"
QPID=; XPID=

echo "== 1. build =="
. tools/lib/firnenv.sh
python3 tools/wayland/gen.py 2>/dev/null | cmp -s - kernel/user/wlproto.fi && ok "wlproto.fi is what gen.py generates" || bad "wlproto.fi differs from gen.py"
bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1 && ok "firnc0 builds $(echo $PROGS | wc -w) programs" || { bad "programs"; tail -12 "$TMPD/b.txt" | sed 's/^/        /'; fin; }
if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$TMPD/k0.img"; ok "kernel supplied"; else
    bash tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1 && ok "the kernel builds" || { bad "kernel"; tail -5 "$TMPD/k.txt" | sed 's/^/        /'; fin; }
fi
GEN="$TMPD/gen"; mkdir -p "$GEN"
wayland-scanner client-header assets/wayland/linux-dmabuf-unstable-v1.xml "$GEN/linux-dmabuf-unstable-v1-client-protocol.h" \
    && wayland-scanner private-code assets/wayland/linux-dmabuf-unstable-v1.xml "$GEN/linux-dmabuf-unstable-v1-protocol.c" \
    && ok "linux-dmabuf client glue generated" || { bad "wayland-scanner"; fin; }
if [ -f "$WLB/musl-root/lib/libwayland-client.a" ] && musl-gcc -static -O2 -nostartfiles \
        -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
        -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -I"$GEN" -o "$TMPD/wldmabuf" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/wldmabuf.c \
        "$WLB/wayland-1.21.0/gen/xdg-shell-protocol.c" "$GEN/linux-dmabuf-unstable-v1-protocol.c" \
        -L"$WLB/musl-root/lib" -lwayland-client -lffi 2> "$TMPD/wl.txt"; then
    ok "wldmabuf: libwayland-client + xdg-shell + linux-dmabuf, static musl"
else
    bad "wldmabuf does not build"; grep -v 'GNU-stack\|deprecated' "$TMPD/wl.txt" | head -8 | sed 's/^/        /'; fin
fi

cat > "$TMPD/g.sh" <<EOS
wayd /tmp/wayland-0 2000000000 20000 t d &
sleep 3
wldmabuf /tmp/wayland-0 &
sleep ${DMABUF_WAIT:-40}
echo ==FIRST-DONE==
wayd /tmp/wayland-1 2000000000 20000 &
sleep 3
wldmabuf /tmp/wayland-1
echo ==W-READY==
sleep 700
EOS
A=(build "$TMPD/disk.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf"
   /bin/ /t/ /tmp/ /dev/ /var/ /var/log/ /etc/ /usr/ /usr/share/ /usr/share/wayd/ "/bin/wldmabuf=$TMPD/wldmabuf" "/t/g.sh=$TMPD/g.sh")
[ -f assets/osum-icons.ttf ] && A+=("/lib/icons.ttf=assets/osum-icons.ttf")
[ -f assets/osum-sans-bold.ttf ] && A+=("/lib/bold.ttf=assets/osum-sans-bold.ttf")
for p in $PROGS; do A+=("/bin/$p=$TMPD/bin/$p.elf"); done
bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/mkfs.txt" 2>&1 && ok "the disk: $(stat -c%s "$TMPD/disk.img") octets" || { bad "mkfs"; tail -3 "$TMPD/mkfs.txt" | sed 's/^/        /'; fin; }

echo "== 2. boot: window server, wayd with dmabuf, the GPU client =="
Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$TMPD/xdisplay" >/dev/null 2>&1 &
XPID=$!
i=0; while [ ! -s "$TMPD/xdisplay" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
XD=":$(head -n1 "$TMPD/xdisplay")"
[ "$XD" = ":" ] && { bad "Xvfb did not start"; fin; }
ACC=(); [ -w /dev/kvm ] && ACC=(-accel kvm -cpu host)
DISPLAY=$XD timeout 600 qemu-system-x86_64 "${ACC[@]}" -kernel "$TMPD/k0.img" -m "${DMABUF_MEM:-512}" \
    -append "${DMABUF_KARGS:-gfx disp wm wmdauer wmshell osum vfs bus} script=sh /t/g.sh;exit" \
    -serial "file:$TMPD/ser.txt" -display gtk,gl=on -no-reboot -vga none -device virtio-vga-gl \
    -drive "file=$TMPD/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$TMPD/qemu.txt" 2>&1 &
QPID=$!
waitfor() {
    local i=0
    while [ $i -lt $(( $2 * 5 )) ]; do
        grep -qaF -- "$1" "$TMPD/ser.txt" 2>/dev/null && return 0
        kill -0 "$QPID" 2>/dev/null || return 1
        sleep 0.2; i=$((i + 1))
    done
    return 1
}
clean() { tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" | tr -d '\r'; }
has()    { grep -qaE -- "$2" <<< "$1" && ok "$3" || bad "$3 -- /$2/ missing"; }
hasnot() { grep -qaE -- "$2" <<< "$1" && bad "$3 -- /$2/ is there" || ok "$3"; }

waitfor "==W-READY==" 300 && ok "both clients ran" || { bad "the script did not get ready"; clean | tail -30 | sed 's/^/        /'; }
OUT=$(clean)
echo "== 3. checks =="
grep -aE "wldmabuf:|wayd-trace dmpx|wayd: (bad|msgs)" <<< "$OUT" | head -40 | sed 's/^/        | /'
has "$OUT" "wldmabuf: dmabuf global bound version=4" "the client binds zwp_linux_dmabuf_v1 version 4"
has "$OUT" "wldmabuf: feedback ok device=0xe280 table_entries=2 table_ok=1 tranche_formats=2 tranche_ok=1" "default feedback: render device, format table (ARGB/XRGB, LINEAR), tranche"
has "$OUT" "wldmabuf: render node fd=[0-9]+ errno=0 gpu_clear=0 first_pixel_before=0x11223344" "the client rendered red on the host GPU and holds stale guest memory"
has "$OUT" "wldmabuf: prime export fd=[0-9]+" "PRIME export of the virgl resource"
has "$OUT" "wldmabuf: committed first_pixel_after=0x[0-9a-f]+ pulled=yes red=yes" "after the commit the shared backing holds the GPU pixels (the compositor pulled them, the client did not)"
has "$OUT" "wayd-trace dmpx [0-9]+ [0-9]+ [0-9]+ (4294901760|16711680)" "wayd read the centre pixel red through the imported buffer"
hasnot "$OUT" "buffer import FAILED" "no protocol error on create_immed"
has "$OUT" "wldmabuf: dmabuf absent" "COUNTER-PROOF: a wayd without the dmabuf argument does not offer the global, the client sees no GPU path"
fin
