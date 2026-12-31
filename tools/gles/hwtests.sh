#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gles/hwtests.sh DEVICE -- the programs in tests/ on the GPU of an OrientOS device over the bridge, with our library and then with Mesa,
#   which shows that the tests ask for the right thing. Exit 1 when one fails with our library. LIBRARY takes a finished libEGL.so.1 instead of building it.
set -euo pipefail
cd "$(dirname "$0")/../.."
DEVICE=${1:?device}
GLES_INCLUDE=${GLES_INCLUDE:-/usr/include}
GBM_INCLUDE=${GBM_INCLUDE:-${GPUREF:-/root/jarvis/data/gpuref}/root/build/mesa-26.1.6/src/gbm/main}
PROGRAMS="images buffers gbm"
. tools/vulkan/hw.sh
ON_DEVICE=/tmp/hwgles
hw_online
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
mkdir "$D/inc" "$D/out"
ln -s "$GBM_INCLUDE/gbm.h" "$D/inc/"
for part in EGL GLES2 GLES3 KHR; do ln -s "$GLES_INCLUDE/$part" "$D/inc/"; done
if [ -n "${LIBRARY:-}" ]; then
    cp "$LIBRARY" "$D/out/libEGL.so.1"
    strip --strip-unneeded "$D/out/libEGL.so.1"
else
    hw_build lib/gles/libgles.fi "$D/out/libEGL.so.1"
fi
hw_build lib/gbm/libgbm.fi "$D/out/libgbm.so.1"
for program in $PROGRAMS; do
    libraries="-l:libEGL.so.1"
    [ "$program" = gbm ] && libraries="$libraries -l:libgbm.so.1"
    # shellcheck disable=SC2086 # several words
    musl-gcc -O1 -I"$D/inc" -o "$D/out/$program" "tools/gles/tests/$program.c" -L"$D/out" $libraries -Wl,--allow-shlib-undefined
done
# Mesa has the functions of OpenGL ES in a library of its own
cat > "$D/run.sh" <<END
cd $ON_DEVICE.tests
/bin/tar -xf $ON_DEVICE.tar
/bin/busybox mkdir -p own
/bin/busybox mv libEGL.so.1 libgbm.so.1 own/
for program in $PROGRAMS; do
    echo "== own \$program"
    LD_LIBRARY_PATH=$ON_DEVICE.tests/own OSUM_VULKAN=gpu ./\$program 2>&1
    echo "RC \$?"
    echo "== mesa \$program"
    LD_PRELOAD=libGLESv2.so.2 ./\$program 2>&1
    echo "mesa RC \$?"
done
END
(cd "$D/out" && tar --format=ustar -cf "$D/tests.tar" ./*)
hw_push "$D/tests.tar" "$ON_DEVICE.tar"
hw_push "$D/run.sh" "$ON_DEVICE.sh"
hw_run "/bin/busybox mkdir -p $ON_DEVICE.tests" 20 > /dev/null
hw_run "/bin/sh $ON_DEVICE.sh" 100 | tee "$D/log"
hw_run "/bin/busybox rm -r $ON_DEVICE.tests $ON_DEVICE.tar $ON_DEVICE.sh" 20 > /dev/null
[ "$(grep -c '^RC 0' "$D/log")" = "$(wc -w <<< "$PROGRAMS")" ]
