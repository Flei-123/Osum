#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/mixed.sh -- a window whose surfaces use different scales fills its frame at 150 % (gate `waymixed`).
#
#   bash tools/wayland/mixed.sh [<work dir>]        (start it through /root/jarvis/bin/heavy)
#
# tools/wayland/wlmixed.c is built like Firefox: a toplevel at the integer output scale, its content at the fractional
# one, plus a one-pixel buffer stretched by wp_viewport. The system scale goes from 100 to 150 % while it runs:
#   - the running client hears the new output scale and fraction
#   - maximized, the configure is the window size / 1.5 and frame, content and stamp are where they belong
#   - the content is not resampled: its one-pixel columns stay one-pixel columns
# Counter-proof: BASE_WAYD=<elf of an older wayd> must fail here.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/summary.sh
. tools/lib/qemu.sh
summary_begin WL-MIXED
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
mkdir -p "$TMPD/bin" "$TMPD/gen"
WLB=${WLBUILD:-/root/wl-build}
XML=${WAYLAND_PROTOCOLS:-/usr/share/wayland-protocols}
PROGS="sh sleep echo cat ls wayd"
PERCENT=150

build_client() {
    local path name
    for path in stable/viewporter/viewporter staging/fractional-scale/fractional-scale-v1; do
        name=$(basename "$path")
        wayland-scanner client-header "$XML/$path.xml" "$TMPD/gen/$name-client-protocol.h" || return 1
        wayland-scanner private-code "$XML/$path.xml" "$TMPD/gen/$name-protocol.c" || return 1
    done
    musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
        -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -I"$TMPD/gen" -o "$TMPD/wlmixed" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/wlmixed.c \
        "$WLB/wayland-1.21.0/gen/xdg-shell-protocol.c" "$TMPD"/gen/*-protocol.c \
        -L"$WLB/musl-root/lib" -lwayland-client -lffi
}

echo "== 1. build =="
. tools/lib/firnenv.sh
bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1 \
    && ok "firnc0 builds $(echo $PROGS | wc -w) programs" || die "the programs do not build" "$TMPD/b.txt"
./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1 \
    && ok "the kernel builds" || die "the kernel does not build" "$TMPD/k.txt"
build_client > "$TMPD/wl.txt" 2>&1 \
    && ok "wlmixed: libwayland-client with viewporter and fractional-scale, static musl" \
    || die "wlmixed does not build (needs $WLB and wayland-protocols)" "$TMPD/wl.txt"

cat > "$TMPD/g.sh" <<EOS
wayd /tmp/wayland-0 2000000000 &
sleep 2
wlmixed /tmp/wayland-0 $PERCENT &
sleep 700
EOS
A=(build "$TMPD/disk.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf"
   "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /t/ /tmp/ /var/ /var/log/ /etc/ /usr/ /usr/share/ /usr/share/wayd/
   "/bin/wlmixed=$TMPD/wlmixed" "/t/g.sh=$TMPD/g.sh")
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
seen()  { clean | grep -ao "wlmixed: $1.*" | tail -1; }
waitfor() { # text seconds
    local i=0
    while [ $i -lt $(( $2 * 5 )) ]; do
        grep -qaF -- "$1" "$TMPD/ser.txt" 2>/dev/null && return 0
        kill -0 "$QPID" 2>/dev/null || return 1
        sleep 0.2; i=$((i + 1))
    done
    return 1
}
waitfor "wlmixed: settled" 400 && ok "the client ran to the maximized window" \
    || { bad "the client did not get to the maximized window"; clean | tail -30 | sed 's/^/        /'; }
clean | grep -a "wlmixed:" | sed 's/^/        /'
sleep 2
printf 'screendump %s\n' "$TMPD/shot.ppm" | timeout 20 socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1
sleep 3

echo "== 3. scales =="
rescaled=$(seen rescaled)
[[ $rescaled == *"out=2 fraction=180"* ]] \
    && ok "the running client hears $PERCENT %: output scale 2, fraction 180/120" || bad "after the scale change: '$rescaled'"
settled=$(seen settled)
[[ $settled == *"max=1"* ]] && ok "the client is maximized" || bad "not maximized: '$settled'"
logical=$(sed -nE 's/.* logical=([0-9]+)x([0-9]+) .*/\1 \2/p' <<< "$settled")
echo "== 4. picture =="
if python3 -I tools/wayland/mixedpix.py "$TMPD/shot.ppm" "$PERCENT" ${logical:-0 0} > "$TMPD/pix.txt" 2>&1; then
    ok "frame, content and stamp fill the window: $(tail -1 "$TMPD/pix.txt")"
else
    bad "the picture is wrong"; sed 's/^/        /' "$TMPD/pix.txt"
fi
summary_emit "$pass" "$fail" 7
