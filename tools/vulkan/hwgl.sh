#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/hwgl.sh DEVICE [SCENE] -- frame times of OpenGL (gl/bench.c) on an OrientOS device over the bridge: our own
#   OpenGL (lib/gles), Mesa's translator Zink on our Vulkan driver, and Mesa's own driver. They take turns twice and the best round counts.
#   Then the pictures of our OpenGL against those of Mesa. Exit 1 when a run stops early or a picture differs by more than rounding.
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
hw_library & library=$!
hw_build lib/gles/libgles.fi "$D/libEGL.so.1"
wait "$library"
cat > "$D/rounds.sh" <<EOF
/bin/busybox mkdir -p $ON_DEVICE.lib
/bin/cp $ON_DEVICE.so $ON_DEVICE.lib/libvulkan.so.1
/bin/busybox mkdir -p $ON_DEVICE.gles
/bin/cp $ON_DEVICE.egl $ON_DEVICE.gles/libEGL.so.1
/bin/busybox ln -sf libEGL.so.1 $ON_DEVICE.gles/libGLESv2.so.2
for round in 1 2; do
echo driver own
LD_LIBRARY_PATH=$ON_DEVICE.gles OSUM_VULKAN=gpu $ON_DEVICE.gl $SCENE 2>&1
echo driver zink
LD_LIBRARY_PATH=$ON_DEVICE.lib OSUM_VULKAN=gpu MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_KOPPER_DISABLE=true $ON_DEVICE.gl $SCENE 2>&1
echo driver mesa
$ON_DEVICE.gl $SCENE 2>&1
done
LD_LIBRARY_PATH=$ON_DEVICE.gles OSUM_VULKAN=gpu $ON_DEVICE.gl --pictures $ON_DEVICE.own > $ON_DEVICE.log 2>&1
$ON_DEVICE.gl --pictures $ON_DEVICE.mesa > $ON_DEVICE.log 2>&1
$ON_DEVICE.gl --compare $ON_DEVICE.own $ON_DEVICE.mesa
/bin/rm $ON_DEVICE.log
EOF
hw_push "$D/bench" "$ON_DEVICE.gl"
hw_push "$D/libvulkan.so.1" "$ON_DEVICE.so"
hw_push "$D/libEGL.so.1" "$ON_DEVICE.egl"
hw_push "$D/rounds.sh" "$ON_DEVICE.sh"
hw_run "/bin/sh $ON_DEVICE.sh" 120 > "$D/log"
grep '^GL renderer\|^GL error' "$D/log" | sort -u || true
[ "$(grep -c '^GL DONE' "$D/log")" = 6 ] || { cat "$D/log"; echo "a run did not finish, the numbers do not count"; exit 1; }
awk '/^driver/ { who = $2 }
     /^GL bench/ { k = $3 " " who; if (!(k in best) || $4 + 0 < best[k] + 0) best[k] = $4 }
     /^GL sum/ { print "sum", $3, who, $4 | "sort -u" }
     END { for (k in best) print k, best[k] | "sort -u" }' "$D/log"
grep '^GL same\|^GL different' "$D/log"
[ "$(grep -c '^GL same' "$D/log")" = 9 ] || { echo "the pictures are not those of Mesa"; exit 1; }
