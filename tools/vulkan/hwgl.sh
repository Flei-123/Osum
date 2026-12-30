#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/hwgl.sh DEVICE [SCENE] -- frame times of OpenGL (gl/bench.c) on an OrientOS device over the bridge: Mesa's translator Zink on our
#   driver against Mesa's own driver. The two take turns twice and the best round counts. Exit 1 when a run stops early.
#   GLES_INCLUDE: folder with the headers of EGL and OpenGL ES, default those of tools/gpuref/zink.sh.
set -euo pipefail
cd "$(dirname "$0")/../.."
DEVICE=${1:?device}
SCENE=${2:-}
GLES_INCLUDE=${GLES_INCLUDE:-${GPUREF:-/root/jarvis/data/gpuref}/root/opt/zink/include}
. tools/vulkan/hw.sh
hw_online
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
mkdir "$D/inc"
for part in EGL GLES2 GLES3 KHR; do ln -s "$GLES_INCLUDE/$part" "$D/inc/"; done
musl-gcc -O2 -I"$D/inc" -o "$D/bench" tools/vulkan/gl/bench.c -lm
hw_library
cat > "$D/rounds.sh" <<EOF
/bin/mkdir -p $ON_DEVICE.lib
/bin/cp $ON_DEVICE.so $ON_DEVICE.lib/libvulkan.so.1
for round in 1 2; do
echo driver own
LD_LIBRARY_PATH=$ON_DEVICE.lib OSUM_VULKAN=gpu MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_KOPPER_DISABLE=true $ON_DEVICE.gl $SCENE 2>&1
echo driver mesa
$ON_DEVICE.gl $SCENE 2>&1
done
EOF
hw_push "$D/bench" "$ON_DEVICE.gl" &
hw_push "$D/libvulkan.so.1" "$ON_DEVICE.so" &
hw_push "$D/rounds.sh" "$ON_DEVICE.sh"
wait
hw_run "/bin/sh $ON_DEVICE.sh" 90 > "$D/log"
grep '^GL renderer\|^GL error' "$D/log" | sort -u || true
[ "$(grep -c '^GL DONE' "$D/log")" = 4 ] || { cat "$D/log"; echo "a run did not finish, the numbers do not count"; exit 1; }
awk '/^driver/ { who = $2 }
     /^GL bench/ { k = $3 " " who; if (!(k in best) || $4 + 0 < best[k] + 0) best[k] = $4 }
     END { for (k in best) print k, best[k] | "sort -u" }' "$D/log"
