#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${MESA_PROBE_WD:-/root/fxhp}
OUT=${1:?output directory}
KERNEL=${KERNEL:?kernel image (osum.mb)}
APK_URL=https://dl-cdn.alpinelinux.org/alpine/v3.24/community/x86_64/kmscube-0_git20220902-r1.apk
APK_SHA256=e9d5baa9008aa5f1c006594fb7a4c7f7c4301f1e64f7fc333156222f00c5c726
LIB=$WD/fx-root/usr/lib
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$OUT"
curl -fsS -m 120 -o "$T/kmscube.apk" "$APK_URL" || { echo "MESAPROBE: download failed"; exit 1; }
[ "$(sha256sum "$T/kmscube.apk" | cut -d' ' -f1)" = "$APK_SHA256" ] || { echo "MESAPROBE: apk hash differs"; exit 1; }
mkdir -p "$T/x" && tar -xzf "$T/kmscube.apk" -C "$T/x" 2>/dev/null
[ -x "$T/x/usr/bin/kmscube" ] || { echo "MESAPROBE: kmscube missing in the apk"; exit 1; }
EXTRA="/usr/lib/libgbm.so.1=$LIB/libgbm.so.1.0.0@755 /usr/lib/libGLESv2.so.2=$LIB/libGLESv2.so.2.0.0@755 /usr/lib/libEGL.so.1=$LIB/libEGL.so.1.0.0@755"
EXTRA="$EXTRA /usr/lib/libgallium-26.1.6.so=$LIB/libgallium-26.1.6.so@755 /usr/lib/libLLVM.so.22.1=$LIB/libLLVM.so.22.1@755"
EXTRA="$EXTRA /usr/lib/gbm/@755 /usr/lib/gbm/dri_gbm.so=$LIB/gbm/dri_gbm.so@755 /usr/bin/kmscube=$T/x/usr/bin/kmscube@755"
env KERNEL="$KERNEL" KARGS="osum vfs gfx nokbd nosched noproc nofs fremdtrace" QEMU_EXTRA="-vga std" TMO=1500 BLOCKS=2000000 EXTRA="$EXTRA" \
    /root/jarvis/bin/heavy bash tools/linuxapps/run.sh "$WD" tools/mesa/guest-probe.sh "$OUT" > "$OUT/run.log" 2>&1
S=$OUT/ser.clean
grep -a "^MESAP\|MESA-LOADER\|EGL user error\|driver missing\|^failed" "$S" | sort | uniq -c | sort -rn | head -20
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
