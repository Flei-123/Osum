#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Runs inside the Debian root of tools/gpuref/build.sh. Result: /opt/zink (EGL, OpenGL ES, GBM over Zink) and /opt/gles
# (deqp-gles2, deqp-gles3, deqp-gles31, glcts). PART: "all", or "tests" for /opt/gles alone.
set -eu
MESA=${1:?mesa directory}
CTS_TAG=${2:?cts tag}
CTS_COMMIT=${3:?cts commit}
JOBS=${4:?jobs}
PART=${5:-all}
PROGRAMS="deqp-gles2 deqp-gles3 deqp-gles31 glcts"
LOGS=/build/zink-logs
mkdir -p "$LOGS"
step() { # <name> <command...>
    local name=$1; shift
    "$@" > "$LOGS/$name.log" 2>&1 || { tail -40 "$LOGS/$name.log"; exit 1; }
}

build_zink() {
    cd "/build/$MESA"
    rm -rf zink
    step zink-setup meson setup zink --prefix=/opt/zink --libdir=lib --buildtype=release -Db_ndebug=false -Dvideo-codecs= -Dbuild-tests=false \
        -Dllvm=disabled -Dgallium-drivers=zink -Dvulkan-drivers= -Dplatforms= -Dglx=disabled -Dglvnd=disabled -Degl=enabled -Dgbm=enabled \
        -Dopengl=true -Dgles1=disabled -Dgles2=enabled -Dgallium-va=disabled -Dgallium-rusticl=false -Dlibunwind=disabled -Dlmsensors=disabled \
        -Dvalgrind=disabled -Dshader-cache=disabled
    step zink-compile ninja -C zink
    step zink-install meson install --no-rebuild -C zink
}

build_tests() {
    cd /build
    rm -rf cts
    step cts-clone git clone -q --depth 1 --branch "$CTS_TAG" https://github.com/KhronosGroup/VK-GL-CTS cts
    cd cts
    [ "$(git rev-parse HEAD)" = "$CTS_COMMIT" ] || { echo "cts commit differs"; exit 1; }
    step cts-fetch python3 external/fetch_sources.py
    step cts-cmake cmake -S . -B out -G Ninja -DCMAKE_BUILD_TYPE=Release -DDEQP_TARGET=surfaceless -DSELECTED_BUILD_TARGETS="${PROGRAMS// /;}"
    # shellcheck disable=SC2086 # several targets
    step cts-compile ninja -C out -j "$JOBS" $PROGRAMS
    rm -rf /opt/gles.new
    mkdir -p /opt/gles.new
    for api in gles2 gles3 gles31; do cp -r "out/modules/$api/deqp-$api" "out/modules/$api/$api" /opt/gles.new/; done
    cp -r out/external/openglcts/modules/. /opt/gles.new/glcts.d
    # in one go, because somebody may be running tests; what runs already keeps its files
    if [ -d /opt/gles ]; then mv /opt/gles /opt/gles.old; fi
    mv /opt/gles.new /opt/gles
    rm -rf /opt/gles.old
    cd /build
    rm -rf cts
}

export DEBIAN_FRONTEND=noninteractive
step apt-update apt-get -y update
step apt-install apt-get -y --no-install-recommends install cmake git ca-certificates libpng-dev libegl-dev libgles-dev mesa-vulkan-drivers
if [ "$PART" = all ]; then
    build_zink &
    zink=$!
fi
build_tests
[ "$PART" != all ] || wait "$zink"
echo "GPUREF zink inner ok"
