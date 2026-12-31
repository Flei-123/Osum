#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/x11/run.sh -- X11 apps on wayd: xterm and a GTK 2 program through xwayland-satellite, started on demand by
# the real launcher (lxapp), with real keyboard and mouse input and the clipboard in both directions.
#   /root/jarvis/bin/heavy bash tools/x11/run.sh [<workdir outside the repo>]
# Needs docker (builds the satellite once, cached) and network. Env: KERNEL=<k0.img> to skip the kernel build.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
HERE=tools/x11
. tools/lib/firnenv.sh
. tools/lib/summary.sh
summary_begin X11
if [ -n "${1:-}" ]; then
    WD=$(realpath -m "$1")
else
    WD=$(mktemp -d)
    trap 'rm -rf "$WD"' EXIT
fi
OUT=$WD/out
ALPINE=${ALPINE_ROOTFS:-/root/fremdquellen/alpine-minirootfs-3.24.2-x86_64.tar.gz}
pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
die() { echo "  FAIL  $*"; summary_emit 0 1; exit 1; }
rm -rf "$OUT" "$WD/root" "$WD/tree"
mkdir -p "$OUT/run" "$WD/root"

echo "== 1. build =="
BINARIES=$(bash $HERE/build.sh 2> "$OUT/build.log") || { tail -20 "$OUT/build.log"; die "xwayland-satellite build"; }
ok "xwayland-satellite built"
python3 -I $HERE/tree.py "$WD/tree" --binaries "$BINARIES" > "$OUT/tree.log" 2>&1 || { tail -10 "$OUT/tree.log"; die "guest tree"; }
tar -xzf "$ALPINE" -C "$WD/root" || die "alpine root"
cp -a -n "$WD/tree/." "$WD/root/" || die "runtime overlay"
python3 -I tools/linuxapps/mkroot.py "$WD/root" "$WD/spec.txt" --base \
    --tree /usr --tree /lib64 --tree /etc > "$OUT/mkroot.log" 2>&1 || die "mkroot"
ok "guest root with glibc runtime, X11 set and xterm"
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$OUT/setsess" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/setsess.c > "$OUT/setsess.log" 2>&1 || die "setsess"

# the session user of the gate and the markers the launcher checks
printf 'root:x:0:0:root:/:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n' > "$OUT/passwd"
printf 'root:x:0:\ntester:x:1000:\n' > "$OUT/group"
printf 'check=/bin/busybox\nproc=busybox\nexec=busybox sh /usr/bin/x11-session.sh\nneeds=runtime-glibc-debian13\nneeds=runtime-x11\n' > "$OUT/lx.app"
echo ok > "$OUT/marker"
grep -v -E '^/etc/(passwd|group)=' "$WD/spec.txt" > "$OUT/spec.base"
EXTRA="/apps/@755 /apps/x11probe.osp/@755 /apps/x11probe.osp/lx.app=$OUT/lx.app@644
 /users/@755 /users/tester/@700:1000:1000 /run/@755 /var/@755 /var/log/@755 /usr/share/lx/@755
 /etc/passwd=$OUT/passwd@644 /etc/group=$OUT/group@644 /bin/setsess=$OUT/setsess@755
 /usr/bin/x11-session.sh=$ROOT/$HERE/guest/session.sh@755 /usr/bin/x11-xterm.sh=$ROOT/$HERE/guest/xterm.sh@755
 /etc/x11-wait.sh=$ROOT/$HERE/guest/wait.sh@644 /etc/x11-after.sh=$ROOT/$HERE/guest/after.sh@644"
for name in x11probe runtime-glibc-debian13 runtime-x11; do
    EXTRA="$EXTRA /usr/share/lx/$name.installed=$OUT/marker@644"
done

echo "== 2. guest =="
EXTRA="$EXTRA" SPEC="$OUT/spec.base" GUI=1 GUI_EXTRA="lxapp rm" DONE=FX-END \
    BLOCKS=${BLOCKS:-2000000} INODES=${INODES:-40000} TMO=${TMO:-2400} MEM=${MEM:-3072} \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" $HERE/guest/boot.sh "$OUT/run" > "$OUT/run.log" 2>&1 &
RUNPID=$!
python3 -I $HERE/drive.py "$OUT/run/ser.txt" "$OUT/run/mon.sock" "$OUT" > "$OUT/drive.log" 2>&1
wait "$RUNPID"
S=$OUT/run/ser.clean
[ -s "$S" ] || { tail -10 "$OUT/run.log"; die "no serial log"; }

echo "== 3. verdict =="
check() { grep -qaF -- "$1" "$S" && ok "$2" || bad "$2 -- no line '$1'"; }
check "X11 env DISPLAY=:0 session=wayland" "the launcher announces DISPLAY=:0 and a Wayland session"
check "X11 before-first-x-client server=none" "no X server before the first X client"
check "X11 after-first-x-client server=running" "the first X client starts the server"
check "PROBE x11 window" "the GTK 2 program opens a window"
check "PROBE x11 click=1" "mouse click reaches the GTK 2 program"
check "PROBE x11 key=a" "typing reaches the GTK 2 program"
check "PROBE wayland paste=from-x11" "clipboard X11 -> Wayland"
check "PROBE x11 paste=from-wayland" "clipboard Wayland -> X11"
check "PROBE xterm typed=hello" "xterm opens and receives typed text"
check "PROBE xterm mouse= 1b 5b 4d 20" "mouse click reaches xterm"
check "X11 after-app-stop server=running" "the X server stays with the session's display server when one app stops"
check "X11 left-after-session=none" "no X server outlives the display server"
check "X11 without-package DISPLAY=unset" "counter-proof: without the X11 package no display is announced"
[ "$fail" -eq 0 ] || { grep -aE '^(X11|PROBE|wayd|lx:)' "$S" | tail -60; tail -20 "$OUT/drive.log"; }
echo "X11: $pass passed, $fail failed"
summary_emit "$pass" "$fail"
[ "$fail" -eq 0 ]
