#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Runs inside the Debian root of tools/gpuref/build.sh. Result: /opt/zink (EGL, OpenGL ES, GBM over Zink) and /opt/gles (deqp-gles2, deqp-gles3).
set -eu
MESA=${1:?mesa directory}
CTS_TAG=${2:?cts tag}
CTS_COMMIT=${3:?cts commit}
JOBS=${4:?jobs}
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
    step cts-cmake cmake -S . -B out -G Ninja -DCMAKE_BUILD_TYPE=Release -DDEQP_TARGET=surfaceless -DSELECTED_BUILD_TARGETS="deqp-gles2;deqp-gles3"
    step cts-compile ninja -C out -j "$JOBS" deqp-gles2 deqp-gles3
    rm -rf /opt/gles
    mkdir -p /opt/gles
    cp -r out/modules/gles2/deqp-gles2 out/modules/gles2/gles2 out/modules/gles3/deqp-gles3 out/modules/gles3/gles3 /opt/gles/
    cd /build
    rm -rf cts
}

export DEBIAN_FRONTEND=noninteractive
step apt-update apt-get -y update
step apt-install apt-get -y --no-install-recommends install cmake git ca-certificates libpng-dev libegl-dev libgles-dev mesa-vulkan-drivers
build_zink &
zink=$!
build_tests
wait "$zink"
echo "GPUREF zink inner ok"
