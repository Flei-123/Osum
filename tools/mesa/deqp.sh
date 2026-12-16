#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin MESADEQP
WD=${MESA_PROBE_WD:-/root/fxhp}
PKG=${MESA_PKG:-$WD/mesa-virgl-26.1.6}
BUILD=${DEQP_BUILD:-/root/deqp-out}
OUT=${1:?output directory}
BASELINE=${DEQP_BASELINE:-tools/mesa/deqp-baseline.txt}
GROUPS_FILE=${DEQP_GROUPS:-tools/mesa/deqp-groups.txt}
T=$(mktemp -d)
XPID=""
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$T"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
field() { sed -n "s/^$1=\(.*\)/\1/p" "$T/verdict.txt" | head -n1; }
if [ -z "${KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$T/k.mb" --stufe 0 > "$T/build.txt" 2>&1 || { tail -5 "$T/build.txt"; summary_emit 0 1 1; exit 1; }
    KERNEL=$T/k.mb
fi
[ -f "$PKG/files.tsv" ] || { bad "no Mesa package at $PKG (tools/mesa/build.sh)"; summary_emit "$pass" "$fail" 1; exit 1; }
[ -x "$BUILD/deqp/deqp-gles2" ] || { bad "no dEQP build at $BUILD (tools/mesa/deqp-build.sh)"; summary_emit "$pass" "$fail" 1; exit 1; }
mkdir -p "$OUT"
Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$T/xdisplay" >/dev/null 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$T/xdisplay" ] && break; sleep 0.1; done
export DISPLAY=":$(head -n1 "$T/xdisplay")"
EXTRA="$(python3 -I tools/mesa/extra.py "$PKG" "$WD/fxrun/spec.txt") $(python3 -I tools/mesa/deqp-extra.py "$BUILD/deqp" /deqp "$WD/fxrun/spec.txt") /etc/deqp-groups.txt=$(realpath "$GROUPS_FILE")@644"
env DISPLAY="$DISPLAY" KERNEL="$KERNEL" EXTRA="$EXTRA" \
    KARGS="osum vfs gfx nokbd nosched noproc nofs fremdtrace" \
    QEMU_EXTRA="-vga none -device virtio-vga-gl -display gtk,gl=on" \
    TMO=${DEQP_TMO:-6600} HEAVY_TIMELIMIT=${DEQP_HEAVY_MINUTES:-120} BLOCKS=${DEQP_BLOCKS:-1000000} INODES=${DEQP_INODES:-8192} \
    /root/jarvis/bin/heavy bash tools/linuxapps/run.sh "$WD" "${GUEST_SCRIPT:-tools/mesa/guest-deqp.sh}" "$OUT" > "$OUT/run.log" 2>&1
S=$OUT/ser.clean
python3 -I tools/mesa/deqpcheck.py "$S" "$BASELINE" > "$T/verdict.txt" 2>&1
cat "$T/verdict.txt"
fbfail=$(grep -a "^DEQPB FBPROBE \(renderbuffer\|size\|texture\)" "$S" | grep -a -c -v "status=0x8cd5")
fbseen=$(grep -a -c "^DEQPB FBPROBE \(renderbuffer\|size\|texture\)" "$S")
[ "$fbseen" -ge 20 ] && [ "$fbfail" = 0 ] && ok "all $fbseen probe framebuffers complete (RGBA8 at max renderbuffer size included)" || bad "framebuffer probe: $fbfail of $fbseen incomplete"
[ "$(field groups)" -ge 1 ] 2>/dev/null && ok "dEQP ran $(field groups) groups in the guest ($(field started) cases started)" || bad "no dEQP group finished"
[ "$(field pass)" -ge 1 ] 2>/dev/null && ok "dEQP passes $(field pass) cases, pass rate $(field pass_rate_milli) per mille" || bad "no dEQP case passed"
[ "$(field regressions)" = 0 ] && ok "no group below the pass-count ratchet in $BASELINE" || bad "$(field regressions) groups below the ratchet"
summary_emit "$pass" "$fail" 4
