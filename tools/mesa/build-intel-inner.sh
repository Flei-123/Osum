#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Runs inside the Alpine build root (tools/mesa/build.sh with MESA_INNER=build-intel-inner.sh): compile and link the Intel
# drivers (iris through gallium, anv as Vulkan ICD), no install. Result: /build/report.txt.
set -eu
VERSION=${1:?mesa version}
BUILD_DEPS="build-base linux-headers meson samurai python3 py3-mako py3-yaml py3-packaging py3-ply py3-cparser bison flex pkgconf libdrm-dev expat-dev zlib-dev zstd-dev wayland-dev wayland-protocols wayland-dev llvm-dev clang-dev clang-static llvm-static libclc-dev spirv-llvm-translator-dev spirv-tools-dev glslang-dev libxcb-dev libx11-dev libxext-dev libxshmfence-dev libxrandr-dev"
apk add --no-cache $BUILD_DEPS > /build/apk-add.log 2>&1 || { tail -5 /build/apk-add.log; exit 1; }
cd "/build/mesa-$VERSION"
export CFLAGS="-O1 -g0" CXXFLAGS="-O1 -g0"
# mesa-clc/precomp-compiler build the Intel shader library at build time (OpenCL C through clang + SPIR-V); intel-rt stays off:
# ray tracing needs a second toolchain and no Surface/HP part we target uses it.
meson setup output \
    --prefix=/usr --libdir=lib --buildtype=release \
    -Db_ndebug=true -Db_lto=false \
    -Dplatforms=wayland \
    -Dgallium-drivers=iris,zink -Dvulkan-drivers=intel -Dvulkan-layers= \
    -Dllvm=enabled -Dmesa-clc=enabled -Dprecomp-compiler=enabled -Dintel-rt=disabled -Dspirv-tools=enabled \
    -Dgallium-rusticl=false -Dgallium-va=disabled -Dgallium-extra-hud=false -Dvideo-codecs= \
    -Dgbm=enabled -Dglx=disabled -Dglvnd=disabled -Dopengl=true -Dgles1=disabled -Dgles2=enabled -Degl=enabled \
    -Dshader-cache=enabled -Dzstd=enabled -Dexpat=enabled -Dxmlconfig=enabled -Dallow-kcmp=enabled \
    -Dlibunwind=disabled -Dlmsensors=disabled -Dvalgrind=disabled -Dbuild-tests=false \
    > /build/meson-setup.log 2>&1 || { tail -40 /build/meson-setup.log; exit 1; }
meson compile -C output > /build/meson-compile.log 2>&1 || { tail -40 /build/meson-compile.log; exit 1; }
{
    for lib in $(find output -name 'libvulkan_intel.so' -o -name 'libgallium*.so' | sort); do
        echo "lib $lib $(stat -c %s "$lib")"
        readelf -d "$lib" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/needed \1/p'
        echo "undefined_dynamic $(nm -D --undefined-only "$lib" | wc -l)"
    done
    echo "icd_entry $(nm -D --defined-only output/src/intel/vulkan/libvulkan_intel.so | grep -c ' vk_icdGetInstanceProcAddr$')"
    echo "iris_objects $(find output -path '*drivers/iris*' -name '*.o' | wc -l)"
    echo "anv_objects $(find output -path '*intel/vulkan*' -name '*.o' | wc -l)"
    echo "done"
} > /build/report.txt
echo "MESABUILD intel ok"
