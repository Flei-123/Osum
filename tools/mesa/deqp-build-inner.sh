#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
TAG=${1:?cts tag}
COMMIT=${2:?cts commit}
JOBS=${3:-8}
apk add --no-cache build-base cmake samurai python3 git linux-headers libpng-dev zlib-dev pkgconf mesa-dev > /build/apk-add.log 2>&1 || { tail -5 /build/apk-add.log; exit 1; }
git clone -q --depth 1 --branch "$TAG" https://github.com/KhronosGroup/VK-GL-CTS /build/cts > /build/git.log 2>&1 || { tail -5 /build/git.log; exit 1; }
cd /build/cts
[ "$(git rev-parse HEAD)" = "$COMMIT" ] || { echo "cts commit differs"; exit 1; }
python3 external/fetch_sources.py > /build/fetch.log 2>&1 || { tail -10 /build/fetch.log; exit 1; }
cmake -S . -B out -G Ninja -DCMAKE_BUILD_TYPE=Release -DDEQP_TARGET=surfaceless -DSELECTED_BUILD_TARGETS="deqp-gles2;deqp-gles3" \
    -DCMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc" > /build/cmake.log 2>&1 || { tail -30 /build/cmake.log; exit 1; }
ninja -C out -j "$JOBS" deqp-gles2 deqp-gles3 > /build/ninja.log 2>&1 || { tail -40 /build/ninja.log; exit 1; }
mkdir -p /build/out
cp out/modules/gles2/deqp-gles2 out/modules/gles3/deqp-gles3 /build/out/
cp -r out/modules/gles2/gles2 /build/out/gles2
cp -r out/modules/gles3/gles3 /build/out/gles3
strip /build/out/deqp-gles2 /build/out/deqp-gles3
gcc -O2 -o /build/out/glprobe /build/glprobe.c -lEGL || exit 1
strip /build/out/glprobe
gcc -O2 -Wall -o /build/out/fbprobe /build/fbprobe.c -lEGL || exit 1
strip /build/out/fbprobe
echo "DEQPBUILD inner ok"
