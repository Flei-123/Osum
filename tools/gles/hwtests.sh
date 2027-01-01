#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gles/hwtests.sh DEVICE -- the programs in tests/ on the GPU of an OrientOS device over the bridge, with our library and then with Mesa to
#   compare (it cannot draw to one layer through an image and crashes on some mistakes). windows.c gets a Wayland server of its own, whose trace
#   says what arrived. Exit 1 when one fails with our library. LIBRARY takes a finished libEGL.so.1 instead of building it.
set -euo pipefail
cd "$(dirname "$0")/../.."
DEVICE=${1:?device}
GLES_INCLUDE=${GLES_INCLUDE:-/usr/include}
GBM_INCLUDE=${GBM_INCLUDE:-${GPUREF:-/root/jarvis/data/gpuref}/root/build/mesa-26.1.6/src/gbm/main}
PROGRAMS=${PROGRAMS:-images buffers gbm opengl windows}
WAYLAND_INCLUDE=${WAYLAND_INCLUDE:-/usr/include}
SHELL_PROTOCOL=/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml
SHARED=opengl # here the CPU takes the draws that the GPU path cannot do yet (modes of polygons, distances, sizes of points); else the GPU is alone
GREEN=4278255360 # the middle of the last window belongs to its lower right quarter, when it stands upright
. tools/vulkan/hw.sh
ON_DEVICE=/tmp/hwgles
hw_online
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
mkdir "$D/inc" "$D/out"
ln -s "$GBM_INCLUDE/gbm.h" "$D/inc/"
for part in EGL GLES2 GLES3 KHR; do ln -s "$GLES_INCLUDE/$part" "$D/inc/"; done
ln -s "$WAYLAND_INCLUDE"/wayland-*.h "$D/inc/"
wayland-scanner client-header "$SHELL_PROTOCOL" "$D/inc/xdg-shell.h"
wayland-scanner private-code "$SHELL_PROTOCOL" "$D/xdg-shell.c"
if [ -n "${LIBRARY:-}" ]; then
    cp "$LIBRARY" "$D/out/libEGL.so.1"
    strip --strip-unneeded "$D/out/libEGL.so.1"
else
    hw_build lib/gles/libgles.fi "$D/out/libEGL.so.1"
fi
hw_build lib/gbm/libgbm.fi "$D/out/libgbm.so.1"
for program in $PROGRAMS; do
    case $program in
        gbm) more="-l:libgbm.so.1" ;;
        windows) more="$D/xdg-shell.c -L/usr/lib/x86_64-linux-gnu -l:libwayland-client.so.0 -l:libwayland-egl.so.1" ;; # only names count here
        *) more= ;;
    esac
    # shellcheck disable=SC2086 # several words
    musl-gcc -O1 -I"$D/inc" -o "$D/out/$program" "tools/gles/tests/$program.c" -L"$D/out" -l:libEGL.so.1 $more -Wl,--allow-shlib-undefined
done
# Mesa has the functions of OpenGL ES in a library of its own
cat > "$D/run.sh" <<END
cd $ON_DEVICE.tests
/bin/tar -xf $ON_DEVICE.tar
/bin/busybox mkdir -p own
/bin/busybox mv libEGL.so.1 libgbm.so.1 own/
export XDG_RUNTIME_DIR=$ON_DEVICE.tests WAYLAND_DISPLAY=desktop
/bin/wayd $ON_DEVICE.tests/desktop 2000000000 0 trace > desktop.log 2>&1 &
desktop=\$!
/bin/busybox sleep 1
for program in $PROGRAMS; do
    who=gpu
    if [ \$program = $SHARED ]; then who=both; fi
    echo "== own \$program"
    LD_LIBRARY_PATH=$ON_DEVICE.tests/own OSUM_VULKAN=\$who ./\$program 2>&1
    echo "RC \$?"
    if [ \$program = windows ]; then /bin/busybox grep dmpx desktop.log | /bin/busybox tail -n 1; fi
    echo "== mesa \$program"
    LD_PRELOAD=libGLESv2.so.2 ./\$program 2>&1
    echo "mesa RC \$?"
done
/bin/busybox kill \$desktop
END
(cd "$D/out" && tar --format=ustar -cf "$D/tests.tar" ./*)
hw_push "$D/tests.tar" "$ON_DEVICE.tar"
hw_push "$D/run.sh" "$ON_DEVICE.sh"
hw_run "/bin/busybox mkdir -p $ON_DEVICE.tests" 20 > /dev/null
hw_run "/bin/sh $ON_DEVICE.sh" 100 | tee "$D/log"
hw_run "/bin/busybox rm -r $ON_DEVICE.tests $ON_DEVICE.tar $ON_DEVICE.sh" 20 > /dev/null
grep -q "^wayd-trace dmpx .* $GREEN\$" "$D/log" || { echo "the desktop did not get the last window"; exit 1; }
[ "$(grep -c '^RC 0' "$D/log")" = "$(wc -w <<< "$PROGRAMS")" ]
