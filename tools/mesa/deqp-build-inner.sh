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
case ${4:-gl} in
    gl) targets="deqp-gles2 deqp-gles3 deqp-gles31 glcts" ;;
    vk) targets="deqp-vk" ;;
    *) echo "unknown API $4"; exit 1 ;;
esac
cmake -S . -B out -G Ninja -DCMAKE_BUILD_TYPE=Release -DDEQP_TARGET=surfaceless -DSELECTED_BUILD_TARGETS="$(echo "$targets" | tr ' ' ';')" \
    -DCMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc" > /build/cmake.log 2>&1 || { tail -30 /build/cmake.log; exit 1; }
# shellcheck disable=SC2086 # a list of targets
ninja -C out -j "$JOBS" $targets > /build/ninja.log 2>&1 || { tail -40 /build/ninja.log; exit 1; }
mkdir -p /build/out
if [ "${4:-gl}" = vk ]; then
    cp out/external/vulkancts/modules/vulkan/deqp-vk /build/out/
    cp -r external/vulkancts/data/vulkan /build/out/vulkan
    cp external/vulkancts/mustpass/main/vk-default.txt /build/out/ && cp -r external/vulkancts/mustpass/main/vk-default /build/out/
    strip /build/out/deqp-vk
    echo "DEQPBUILD inner ok"
    exit 0
fi
for api in gles2 gles3 gles31; do
    cp "out/modules/$api/deqp-$api" /build/out/
    cp -r "out/modules/$api/$api" "/build/out/$api"
    strip "/build/out/deqp-$api"
done
cp -r out/external/openglcts/modules /build/out/glcts.d
rm -rf /build/out/glcts.d/CMakeFiles /build/out/glcts.d/*.a /build/out/glcts.d/runner
strip /build/out/glcts.d/glcts
gcc -O2 -o /build/out/glprobe /build/glprobe.c -lEGL || exit 1
strip /build/out/glprobe
gcc -O2 -Wall -o /build/out/fbprobe /build/fbprobe.c -lEGL || exit 1
strip /build/out/fbprobe
echo "DEQPBUILD inner ok"
