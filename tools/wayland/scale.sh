#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/scale.sh -- wayd honours the system UI scale for every Wayland client (gate `wayscale`).
#
#   bash tools/wayland/scale.sh [<work dir>]        (start it through /root/jarvis/bin/heavy)
#
# One test client (tools/wayland/wlscale.c) behaves like a HiDPI-aware GTK/Firefox: it reads wl_output.scale, draws a header
# with two tabs at that scale and sets wl_surface.set_buffer_scale. Booted twice, at uiscale=2 and at uiscale=1 (control):
#   - wl_output.scale = the system scale, and the surface got wl_surface.enter
#   - the window is the buffer 1:1 in pixels (logical x scale) and the header is HEADER_H x scale pixels tall on the screen
#   - a click on a tab lands on that tab in LOGICAL coordinates (pointer events are pixels / scale)
#   - maximize: xdg_toplevel.configure carries the logical size (pixels / scale)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
note(){ printf '        %s\n' "$1"; }

TMPD=${1:-$(mktemp -d)}
[ -n "${1:-}" ] || trap 'rm -rf "$TMPD"' EXIT
mkdir -p "$TMPD/bin"
WLB=${WLBUILD:-/root/wl-build}
PROGS="sh sleep echo cat ls wayd"
HEADER_H=30; TAB_W=100; LOGICAL_W=240; LOGICAL_H=120
TAB1_RGB="200,50,50"; TAB2_RGB="50,50,200"
HIT_TOLERANCE=2
MAXIMIZE_SECS=40

echo "== 1. build =="
. tools/lib/firnenv.sh
if bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1; then
    ok "firnc0 builds $(echo $PROGS | wc -w) programs"
else
    bad "the programs do not build"; tail -15 "$TMPD/b.txt" | sed 's/^/        /'
    echo "WL-SCALE: $pass passed, $fail failed"; exit 1
fi
if ./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1; then
    ok "the kernel builds"
else
    bad "the kernel does not build"; tail -5 "$TMPD/k.txt" | sed 's/^/        /'
    echo "WL-SCALE: $pass passed, $fail failed"; exit 1
fi
if [ -f "$WLB/musl-root/lib/libwayland-client.a" ] && musl-gcc -static -O2 -nostartfiles \
        -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
        -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -o "$TMPD/wlscale" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/wlscale.c \
        "$WLB/wayland-1.21.0/gen/xdg-shell-protocol.c" \
        -L"$WLB/musl-root/lib" -lwayland-client -lffi 2>"$TMPD/wl.txt"; then
    ok "wlscale: a Wayland program, libwayland-client + xdg-shell, static musl"
else
    bad "wlscale does not build (needs $WLB)"
    grep -v 'GNU-stack\|deprecated' "$TMPD/wl.txt" | head -5 | sed 's/^/        /'
    echo "WL-SCALE: $pass passed, $fail failed"; exit 1
fi

cat > "$TMPD/g.sh" <<EOS
wayd /tmp/wayland-0 2000000000 ${WAYD_TRACE:-} &
sleep 2
wlscale /tmp/wayland-0 700 S maximize $((MAXIMIZE_SECS * 1000)) &
sleep 5
echo ==W-READY==
sleep 700
echo ==FERTIG==
EOS
A=(build "$TMPD/disk.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf"
   "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /t/ /tmp/ /var/ /var/log/ /etc/ /usr/ /usr/share/ /usr/share/wayd/
   "/bin/wlscale=$TMPD/wlscale" "/t/g.sh=$TMPD/g.sh")
[ -f assets/osum-icons.ttf ] && A+=("/lib/icons.ttf=assets/osum-icons.ttf")
[ -f assets/osum-sans-bold.ttf ] && A+=("/lib/bold.ttf=assets/osum-sans-bold.ttf")
for p in $PROGS; do
    if [ "$p" = wayd ] && [ -n "${BASE_WAYD:-}" ]; then A+=("/bin/wayd=$BASE_WAYD"); else A+=("/bin/$p=$TMPD/bin/$p.elf"); fi
done
bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/mkfs.txt" 2>&1 \
    && ok "the disk: $(stat -c%s "$TMPD/disk.img") octets" \
    || { bad "mkfs"; tail -3 "$TMPD/mkfs.txt" | sed 's/^/        /'; echo "WL-SCALE: $pass passed, $fail failed"; exit 1; }

SOCK="$TMPD/mon.sock"
QPID=
trap 'kill $QPID 2>/dev/null; [ -n "${1:-}" ] || rm -rf "$TMPD"' EXIT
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
L() { clean | grep -ao "wlscale\[S\]: .*"; }
klick() {
    python3 tools/themestore/click.py "$1,$2" > "$TMPD/c.txt" 2>/dev/null
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/c.txt" > /dev/null 2>&1
    sleep 2
}
shot() {
    printf 'screendump %s\n' "$1" | timeout 20 socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
    sleep 3
}
# ppm x y r,g,b -> how many pixels going down from (x,y) keep that colour; also prints the screen width as 2nd word
run_down() {
    python3 -I - "$@" <<'PYEOF'
import sys
f = open(sys.argv[1], 'rb').read()
parts = f.split(None, 4)
w, h = int(parts[1]), int(parts[2])
off = len(f) - w * h * 3
x, y = int(sys.argv[2]), int(sys.argv[3])
want = tuple(int(v) for v in sys.argv[4].split(','))
n = 0
while y + n < h and tuple(f[off + ((y + n) * w + x) * 3: off + ((y + n) * w + x) * 3 + 3]) == want:
    n += 1
print(n, w)
PYEOF
}
has()    { grep -qaF -- "$2" <<< "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
num() { sed -E "s/.* $2=([0-9]+).*/\1/" <<< "$1" | head -1; }
near() { # value expected tolerance
    local d=$(( $1 - $2 )); [ "${d#-}" -le "$3" ]
}

run_case() { # <ui scale>
    local S=$1 geom gx gy line tab1 tab2 hh sw cfg cw
    echo "== scale $S: boot =="
    rm -f "$SOCK" "$TMPD/ser.txt"
    local acc=(); [ -w /dev/kvm ] && acc=(-accel kvm -cpu host)
    timeout 900 qemu-system-x86_64 "${acc[@]}" -kernel "$TMPD/k0.img" -m 768 \
        -append "gfx disp wm wmdauer wmshell osum vfs bus uiscale=$S script=sh /t/g.sh;exit" \
        -serial "file:$TMPD/ser.txt" -display none -no-reboot -vga std \
        -monitor "unix:$SOCK,server,nowait" \
        -drive "file=$TMPD/disk.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$TMPD/qemu.txt" 2>&1 &
    QPID=$!
    waitfor "==W-READY==" 400 && ok "scale $S: wayd and the client are up" || { bad "scale $S: the script did not get ready"; clean | tail -30 | sed 's/^/        /'; }
    waitfor "window up" 60
    sleep 2
    line=$(L)
    has "$line" "output scale=$S entered=1" "scale $S: wl_output.scale is the system scale and the surface entered the output"
    has "$line" "window up logical=${LOGICAL_W}x${LOGICAL_H} buffer=$((LOGICAL_W * S))x$((LOGICAL_H * S)) scale=$S" "scale $S: the client drew a $((LOGICAL_W * S))x$((LOGICAL_H * S)) buffer with buffer scale $S"
    geom=$(clean | grep -ao "wayd: window c=0 x=[0-9]* y=[0-9]* inx=[0-9]* iny=[0-9]* w=[0-9]* h=[0-9]*" | tail -1)
    note "$geom"
    gx=$(( $(num "$geom" x) + $(num "$geom" inx) )); gy=$(( $(num "$geom" y) + $(num "$geom" iny) ))
    [ "$(num "$geom" w)" = "$((LOGICAL_W * S))" ] && [ "$(num "$geom" h)" = "$((LOGICAL_H * S))" ] \
        && ok "scale $S: the window is the buffer 1:1 in pixels" || bad "scale $S: window size in '$geom'"
    shot "$TMPD/s$S.ppm"
    read -r hh sw <<< "$(run_down "$TMPD/s$S.ppm" $((gx + 5 * S)) $((gy + 1)) "$TAB1_RGB")"
    [ "$hh" -ge $((HEADER_H * S - 2)) ] && [ "$hh" -le $((HEADER_H * S)) ] \
        && ok "scale $S: the header is $hh pixels tall (want $((HEADER_H * S)) = ${HEADER_H} x $S)" || bad "scale $S: header height $hh pixels, want $((HEADER_H * S))"

    klick $((gx + (TAB_W + 20) * S)) $((gy + 15 * S))
    has "$(L)" "button x=" "scale $S: a click reaches the client"
    line=$(L | grep -a "button x=" | tail -1); note "$line"
    [ "$(num "$line" tab)" = 2 ] && near "$(num "$line" x)" $((TAB_W + 20)) $HIT_TOLERANCE && near "$(num "$line" y)" 15 $HIT_TOLERANCE \
        && ok "scale $S: the click on tab 2 arrives as logical $((TAB_W + 20)),15" || bad "scale $S: tab 2 click '$line'"
    klick $((gx + 20 * S)) $((gy + 15 * S))
    line=$(L | grep -a "button x=" | tail -1); note "$line"
    [ "$(num "$line" tab)" = 1 ] && near "$(num "$line" x)" 20 $HIT_TOLERANCE \
        && ok "scale $S: the click on tab 1 arrives as logical 20,15" || bad "scale $S: tab 1 click '$line'"

    echo "== scale $S: maximize =="
    waitfor "maximized=1" $((MAXIMIZE_SECS + 20)) && ok "scale $S: xdg_toplevel.configure after set_maximized" || bad "scale $S: no configure"
    cfg=$(L | grep -a "configure w=.*maximized=1" | tail -1); note "$cfg"
    cw=$(num "$cfg" w)
    [ -n "$cw" ] && [ $((cw * S)) -le "$sw" ] && [ $((cw * S)) -ge $((sw * 8 / 10)) ] \
        && ok "scale $S: the configure width is logical: $cw x $S fills the $sw pixel screen" || bad "scale $S: configure width '$cw' x $S against screen $sw"
    kill $QPID 2>/dev/null
    wait $QPID 2>/dev/null
    QPID=
}

run_case 2
run_case 1
echo "WL-SCALE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
