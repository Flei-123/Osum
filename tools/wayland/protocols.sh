#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/protocols.sh -- the Wayland globals beyond the window basics (gate `wayproto`).
#
#   bash tools/wayland/protocols.sh [<work dir>]        (start it through /root/jarvis/bin/heavy)
#
# One libwayland client (tools/wayland/wlprot.c), booted at uiscale=2 so every size and scale differs from the default:
#   - xdg-output: logical size = screen / scale, name
#   - fractional-scale: preferred_scale in 120ths
#   - presentation-time: clock, presented for a shown frame, discarded for a surface that goes away
#   - primary selection: a wrong serial is refused; the marked text reaches the own and a second client
#   - xdg-activation: a minimised window comes back only with a genuine token
#   - text-input v3: enter and leave follow the keyboard focus
#   - idle-inhibit: the idle clock stays low only while a visible surface holds an inhibitor
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/summary.sh
. tools/lib/qemu.sh
summary_begin WL-PROTOCOLS
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
die() { bad "$1"; [ -f "${2:-}" ] && tail -15 "$2" | sed 's/^/        /'; summary_emit "$pass" "$fail"; exit 1; }

TMPD=${1:-$(mktemp -d)}
QPID=0
cleanup() { [ "$QPID" = 0 ] || kill "$QPID" 2>/dev/null; [ -n "$1" ] || rm -rf "$TMPD"; }
trap 'cleanup "${KEEP:-}"' EXIT
KEEP=${1:-}
mkdir -p "$TMPD/bin" "$TMPD/gen"
WLB=${WLBUILD:-/root/wl-build}
XML=${WAYLAND_PROTOCOLS:-/usr/share/wayland-protocols}
PROGS="sh sleep echo cat ls wayd"
PROTOCOLS="stable/presentation-time/presentation-time staging/fractional-scale/fractional-scale-v1
    staging/xdg-activation/xdg-activation-v1 unstable/xdg-output/xdg-output-unstable-v1
    unstable/primary-selection/primary-selection-unstable-v1
    unstable/text-input/text-input-unstable-v3 unstable/idle-inhibit/idle-inhibit-unstable-v1"

build_client() {
    local path name
    for path in $PROTOCOLS; do
        name=$(basename "$path")
        wayland-scanner client-header "$XML/$path.xml" "$TMPD/gen/$name-client-protocol.h" || return 1
        wayland-scanner private-code "$XML/$path.xml" "$TMPD/gen/$name-protocol.c" || return 1
    done
    musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
        -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -I"$TMPD/gen" -o "$TMPD/wlprot" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/wlprot*.c \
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
    && ok "wlprot: libwayland-client with seven protocol extensions, static musl" \
    || die "wlprot does not build (needs $WLB and wayland-protocols)" "$TMPD/wl.txt"

cat > "$TMPD/g.sh" <<EOS
wayd /tmp/wayland-0 2000000000 &
sleep 2
wlprot /tmp/wayland-0 A &
sleep 2
wlprot /tmp/wayland-0 B &
sleep 900
EOS
A=(build "$TMPD/disk.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf"
   "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /t/ /tmp/ /var/ /var/log/ /etc/ /usr/ /usr/share/ /usr/share/wayd/
   "/bin/wlprot=$TMPD/wlprot" "/t/g.sh=$TMPD/g.sh")
for p in $PROGS; do A+=("/bin/$p=$TMPD/bin/$p.elf"); done
bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/mkfs.txt" 2>&1 \
    && ok "the disk: $(stat -c%s "$TMPD/disk.img") octets" || die "mkfs" "$TMPD/mkfs.txt"

echo "== 2. boot =="
SOCK="$TMPD/mon.sock"
rm -f "$SOCK" "$TMPD/ser.txt"
acc=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && acc=(-cpu host)
timeout 900 $QEMU_X86 "${acc[@]}" -kernel "$TMPD/k0.img" -m 768 \
    -append "gfx disp wm wmdauer wmshell osum vfs bus uiscale=2 script=sh /t/g.sh;exit" \
    -serial "file:$TMPD/ser.txt" -display none -no-reboot -vga std \
    -monitor "unix:$SOCK,server,nowait" \
    -drive "file=$TMPD/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$TMPD/qemu.txt" 2>&1 &
QPID=$!

clean() { tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" | tr -d '\r'; }
L() { clean | grep -ao "wlprot\[[AB]\] .*"; }
waitfor() { # text seconds
    local i=0
    while [ $i -lt $(( $2 * 5 )) ]; do
        grep -qaF -- "$1" "$TMPD/ser.txt" 2>/dev/null && return 0
        kill -0 "$QPID" 2>/dev/null || return 1
        sleep 0.2; i=$((i + 1))
    done
    return 1
}
expect() { # exact line, label
    grep -qxF -- "$1" <<< "$LINES_SEEN" && ok "$2" || bad "$2 -- '$1' missing"
}

waitfor "wlprot[A] waiting for a key" 400 || { bad "client A did not get to the key"; clean | tail -30 | sed 's/^/        /'; }
sleep 2
printf 'sendkey a\n' > "$TMPD/key.txt"
python3 tools/wm/monitor.py "$SOCK" "$TMPD/key.txt" > /dev/null 2>&1
waitfor "wlprot[B] done" 180 || bad "client B did not finish"

echo "== 3. protocols =="
LINES_SEEN=$(L)
sed 's/^/        /' <<< "$LINES_SEEN"
expect "wlprot[A] globals output=1 presentation=1 fractional=1 activation=1 primary=1 textinput=1 inhibit=1" "all seven globals are announced"
expect "wlprot[A] output position=0,0" "xdg-output: position"
size=$(grep -m1 -o "output size=.*" <<< "$LINES_SEEN" || true)
if [[ $size =~ size=([0-9]+)x([0-9]+)\ of=([0-9]+)x([0-9]+) ]] && [ "${BASH_REMATCH[3]}" -gt 0 ] \
        && [ $((BASH_REMATCH[1] * 2)) -eq "${BASH_REMATCH[3]}" ] && [ $((BASH_REMATCH[2] * 2)) -eq "${BASH_REMATCH[4]}" ]; then
    ok "xdg-output: the logical size is half the screen at scale 2 ($size)"
else
    bad "xdg-output: logical size at scale 2 ($size)"
fi
expect "wlprot[A] output name=wayd-0" "xdg-output: name"
expect "wlprot[A] output wl-name=wayd-0" "wl_output v4: name (xwayland-satellite requires it)"
expect "wlprot[A] fractional preferred=240" "fractional-scale: 200 % is 240/120"
grep -qE "^wlprot\[A\] presentation clock=1 presented=1 refresh=[1-9][0-9]* monotonic=1$" <<< "$LINES_SEEN" \
    && ok "presentation-time: presented with a monotonic time and a refresh interval" || bad "presentation-time: presented"
expect "wlprot[A] presentation discarded=1" "presentation-time: discarded when the surface goes away"
expect "wlprot[A] primary bad-serial-cancelled=1" "primary selection: a made-up serial is refused"
expect "wlprot[A] primary self=marked by A" "primary selection: the own client reads the mark"
expect "wlprot[B] primary peer=marked by A" "primary selection: a second client reads the mark"
expect "wlprot[A] textinput enter own=1" "text-input: enter when the window takes the keyboard focus"
expect "wlprot[A] textinput leave own=1" "text-input: leave when another client takes the focus"
expect "wlprot[B] textinput enter own=1" "text-input: the second client is entered"
expect "wlprot[A] idle grows=1" "idle-inhibit: the idle clock runs without an inhibitor (baseline)"
expect "wlprot[A] idle inhibited=1" "idle-inhibit: a visible surface with an inhibitor keeps the clock low"
expect "wlprot[A] idle unseen-grows=1" "idle-inhibit: an inhibitor on a surface without a window does not count"
expect "wlprot[A] activation minimised-held=1" "xdg-activation: a minimised window draws no frames (baseline)"
expect "wlprot[A] activation bogus-held=1" "xdg-activation: a made-up token changes nothing"
expect "wlprot[A] activation restored=1" "xdg-activation: a genuine token brings the window back"
summary_emit "$pass" "$fail"
