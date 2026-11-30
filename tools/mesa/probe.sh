#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${MESA_PROBE_WD:-/root/fxhp}
PKG=${MESA_PKG:-$WD/mesa-virgl-26.1.6}
OUT=${1:?output directory}
KERNEL=${KERNEL:?kernel image (osum.mb)}
APK_URL=https://dl-cdn.alpinelinux.org/alpine/v3.24/community/x86_64/kmscube-0_git20220902-r1.apk
APK_SHA256=e9d5baa9008aa5f1c006594fb7a4c7f7c4301f1e64f7fc333156222f00c5c726
T=$(mktemp -d)
XPID=""
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$T"' EXIT
[ -f "$PKG/files.tsv" ] || { echo "MESAPROBE: no Mesa package at $PKG (tools/mesa/build.sh)"; exit 1; }
Xvfb -displayfd 3 -screen 0 800x600x24 -nolisten tcp 3>"$T/xdisplay" >/dev/null 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$T/xdisplay" ] && break; sleep 0.1; done
export DISPLAY=":$(head -n1 "$T/xdisplay")"
mkdir -p "$OUT"
curl -fsS -m 120 -o "$T/kmscube.apk" "$APK_URL" || { echo "MESAPROBE: download failed"; exit 1; }
[ "$(sha256sum "$T/kmscube.apk" | cut -d' ' -f1)" = "$APK_SHA256" ] || { echo "MESAPROBE: apk hash differs"; exit 1; }
mkdir -p "$T/x" && tar -xzf "$T/kmscube.apk" -C "$T/x" 2>/dev/null
[ -x "$T/x/usr/bin/kmscube" ] || { echo "MESAPROBE: kmscube missing in the apk"; exit 1; }
EXTRA="$(python3 -I tools/mesa/extra.py "$PKG" "$WD/fxrun/spec.txt") /usr/bin/kmscube=$T/x/usr/bin/kmscube@755"
env DISPLAY="$DISPLAY" KERNEL="$KERNEL" KARGS="osum vfs gfx nokbd nosched noproc nofs fremdtrace" QEMU_EXTRA="${MESA_PROBE_DEVICE:--vga none -device virtio-vga-gl -display gtk,gl=on}" TMO=${MESA_PROBE_TMO:-420} BLOCKS=${MESA_PROBE_BLOCKS:-600000} EXTRA="$EXTRA" \
    /root/jarvis/bin/heavy bash tools/linuxapps/run.sh "$WD" tools/mesa/guest-probe.sh "$OUT" > "$OUT/run.log" 2>&1 &
RUN=$!
for _ in $(seq 400); do grep -qa "^MESAP shots" "$OUT/ser.txt" 2>/dev/null && break; kill -0 "$RUN" 2>/dev/null || break; sleep 1; done
sleep "${MESA_PROBE_SHOT_DELAY:-15}"
python3 -I tools/mesa/shots.py "$OUT/mon.sock" "$OUT/shots" "${MESA_PROBE_SHOTS:-6}" "${MESA_PROBE_INTERVAL:-4}" > "$OUT/shots.txt" 2>&1
wait "$RUN"
S=$OUT/ser.clean
cat "$OUT/shots.txt"
grep -a "^MESAP\|renderer\|MESA-LOADER\|EGL user error\|driver missing\|^failed" "$S" | sort | uniq -c | sort -rn | head -30
echo "failing ioctls (request code, errno):"
grep -a "^sys: FAIL nr16 " "$S" | awk '{print $4, $10}' | python3 -I -c '
import collections
import sys
counts = collections.Counter()
for line in sys.stdin:
    err, request = line.split()
    counts[(hex(int(request) & 0xFFFFFFFF), err)] += 1
for (request, err), n in sorted(counts.items()):
    print(n, request, err)
'
