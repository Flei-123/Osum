#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Runs inside the Debian root of tools/gpuref/build.sh. Result: /opt/ref (driver, simulated GPU, tools) and /build/<mesa>/output.
set -eu
MESA=${1:?mesa directory}
BUILD_DEPS="build-essential meson ninja-build pkg-config python3 python3-mako python3-yaml python3-packaging python3-ply python3-pycparser
bison flex libdrm-dev libexpat1-dev zlib1g-dev libzstd-dev llvm-19-dev libclang-19-dev clang-19 libclang-cpp19-dev libclc-19-dev
libllvmspirvlib-19-dev spirv-tools glslang-tools libvulkan-dev libvulkan1 vulkan-tools libncurses-dev"
apt_get() { DEBIAN_FRONTEND=noninteractive apt-get -y --no-install-recommends "$@" >> /build/apt.log 2>&1 || { tail -5 /build/apt.log; exit 1; }; }
apt_get update
apt_get install $BUILD_DEPS
cd "/build/$MESA"
step() { # <name> <command...>
    local name=$1; shift
    "$@" > "/build/$name.log" 2>&1 || { tail -40 "/build/$name.log"; exit 1; }
}
COMMON="--prefix=/opt/ref --libdir=lib --buildtype=release -Db_ndebug=false -Dvideo-codecs= -Dbuild-tests=false -Dintel-rt=disabled -Dgallium-rusticl=false -Dlibunwind=disabled -Dlmsensors=disabled -Dvalgrind=disabled -Dgallium-drivers= -Dplatforms= -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dopengl=false -Dgles1=disabled -Dgles2=disabled"
step clc-setup meson setup clc $COMMON -Dllvm=enabled -Dmesa-clc=enabled -Dinstall-mesa-clc=true -Dvulkan-drivers=
step clc-compile ninja -C clc src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2
install -m 755 clc/src/compiler/clc/mesa_clc clc/src/compiler/spirv/vtn_bindgen2 /usr/bin/
step setup meson setup output $COMMON -Dllvm=disabled -Dmesa-clc=system -Dspirv-tools=enabled -Dvulkan-drivers=intel -Dtools=intel,drm-shim
step compile ninja -C output
step install meson install --no-rebuild -C output
echo "GPUREF inner ok"
