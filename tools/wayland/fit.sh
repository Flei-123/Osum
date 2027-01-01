#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/fit.sh -- a toplevel larger than the work area gets a window, whether the client obeys the size
# request or keeps its buffer, and a frameless client goes fullscreen and back (gate `wayfit`).
#
#   bash tools/wayland/fit.sh [<work dir>]        (start it through /root/jarvis/bin/heavy)
#
# Counter-proof: BASE_WAYD=<elf of an older wayd> must fail here.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/summary.sh
. tools/lib/qemu.sh
summary_begin WL-FIT
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
die() { bad "$1"; [ -f "${2:-}" ] && tail -15 "$2" | sed 's/^/        /'; summary_emit "$pass" "$fail"; exit 1; }

KEEP=${1:-}
TMPD=${KEEP:-$(mktemp -d)}
QPID=0
cleanup() { [ "$QPID" = 0 ] || kill "$QPID" 2>/dev/null; [ -n "$KEEP" ] || rm -rf "$TMPD"; }
trap cleanup EXIT
mkdir -p "$TMPD/bin"
WLB=${WLBUILD:-/root/wl-build}
PROGS="sh sleep echo cat ls wayd"

echo "== 1. build =="
. tools/lib/firnenv.sh
bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1 \
    && ok "firnc0 builds $(echo $PROGS | wc -w) programs" || die "the programs do not build" "$TMPD/b.txt"
./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1 \
    && ok "the kernel builds" || die "the kernel does not build" "$TMPD/k.txt"
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
    -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -o "$TMPD/wlfit" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/wlfit.c \
    "$WLB/wayland-1.21.0/gen/xdg-shell-protocol.c" -L"$WLB/musl-root/lib" -lwayland-client -lffi > "$TMPD/wl.txt" 2>&1 \
    && ok "wlfit: libwayland-client, static musl" || die "wlfit does not build (needs $WLB)" "$TMPD/wl.txt"

cat > "$TMPD/g.sh" <<EOS
wayd /tmp/wayland-0 2000000000 0 trace &
sleep 2
wlfit /tmp/wayland-0 keep &
sleep 40
wlfit /tmp/wayland-0 shrink &
sleep 120
wlfit /tmp/wayland-0 full &
sleep 600
EOS
A=(build "$TMPD/disk.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf"
   "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /t/ /tmp/ /var/ /var/log/ /etc/ /usr/ /usr/share/ /usr/share/wayd/
   "/bin/wlfit=$TMPD/wlfit" "/t/g.sh=$TMPD/g.sh")
for p in $PROGS; do
    if [ "$p" = wayd ] && [ -n "${BASE_WAYD:-}" ]; then A+=("/bin/wayd=$BASE_WAYD"); else A+=("/bin/$p=$TMPD/bin/$p.elf"); fi
done
bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/mkfs.txt" 2>&1 \
    && ok "the disk: $(stat -c%s "$TMPD/disk.img") octets" || die "mkfs" "$TMPD/mkfs.txt"

echo "== 2. boot =="
SOCK="$TMPD/mon.sock"
rm -f "$SOCK" "$TMPD/ser.txt"
acc=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && acc=(-cpu host)
timeout 900 $QEMU_X86 "${acc[@]}" -kernel "$TMPD/k0.img" -m 768 \
    -append "gfx disp wm wmdauer wmshell osum vfs bus uiscale=1 script=sh /t/g.sh;exit" \
    -serial "file:$TMPD/ser.txt" -display none -no-reboot -vga std \
    -monitor "unix:$SOCK,server,nowait" \
    -drive "file=$TMPD/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$TMPD/qemu.txt" 2>&1 &
QPID=$!
clean() { tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" | tr -d '\r'; }
waitfor() { # text seconds
    local i=0
    while [ $i -lt $(( $2 * 5 )) ]; do
        grep -qaF -- "$1" "$TMPD/ser.txt" 2>/dev/null && return 0
        kill -0 "$QPID" 2>/dev/null || return 1
        sleep 0.2; i=$((i + 1))
    done
    return 1
}
waitfor "wlfit: shrink" 400 || bad "the clients did not finish"

echo "== 3. windows =="
keep=$(clean | grep -ao "wlfit: keep .*" | tail -1)
shrink=$(clean | grep -ao "wlfit: shrink .*" | tail -1)
asked() { sed -nE 's/.* asked=([0-9]+)x.*/\1/p' <<< "$1"; }
[ "$(asked "$keep")" -gt 0 ] 2>/dev/null && [ "$(asked "$keep")" -lt 1280 ] && [ "$(asked "$keep")" = "$(asked "$shrink")" ] \
    && ok "one size request, not drifting with empty commits: $keep" || bad "size request: '$keep' / '$shrink'"
clean | grep -aq "wayd: window c=.* w=1280 h=720" \
    && ok "the client that keeps its buffer has a window" || bad "the client that keeps its buffer has no window"
clean | grep -a "wayd: window c=" | grep -avq "w=1280 " \
    && ok "the client that shrinks has a smaller window" || bad "no smaller window"
[[ $shrink == *"released=1"* ]] && ok "its replaced buffer was released" || bad "the replaced buffer was not released: '$shrink'"
echo "== 4. Alt+F4 on a frameless window =="
press() { echo "sendkey alt-f4" | socat -t5 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; }
press
waitfor "wlfit: close asked 1" 60 && ok "the client is asked to close" || bad "no close request reached the client"
press
waitfor "wlfit: close asked 2" 60 && ok "its window survived and can be asked again" || bad "the window did not survive the request"
echo "== 5. fullscreen and back =="
waitfor "wlfit: full done" 240 || bad "the fullscreen client did not finish"
before=$(clean | grep -ao "wlfit: before size=.*" | tail -1)
inside=$(clean | grep -ao "wlfit: fullscreen=.*" | sed -n 1p)
after=$(clean | grep -ao "wlfit: fullscreen=.*" | sed -n 2p)
screen=$(clean | sed -nE 's/.*wm: voll id=[0-9]+ an=1 x=0 y=0 w=([0-9]+) h=([0-9]+).*/\1x\2/p' | tail -1)
[ -n "$screen" ] && [ "$inside" = "wlfit: fullscreen=1 size=$screen" ] \
    && ok "set_fullscreen: the client is told the state and the whole screen ($screen)" || bad "fullscreen: '$inside', screen '$screen'"
[ -n "$before" ] && [ "$after" = "wlfit: fullscreen=0 size=${before#*size=}" ] \
    && ok "unset_fullscreen: the old size is back (${before#*size=})" || bad "after fullscreen: '$after', before '$before'"
FRAMELESS=2 # wmlayout.F_NODECO
flags=$(clean | sed -nE 's/.*wm: voll id=[0-9]+ an=0 .* fl=([0-9]+).*/\1/p' | tail -1)
[ -n "$flags" ] && [ $((flags & FRAMELESS)) -ne 0 ] \
    && ok "a window with its own frame gets no title bar afterwards" || bad "flags after fullscreen: '$flags', expected bit $FRAMELESS"
[ "$fail" -eq 0 ] || clean | grep -a "wlfit\|wayd: " | grep -av wayd-trace | tail -20 | sed 's/^/        /'
summary_emit "$pass" "$fail" 10
