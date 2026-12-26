#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Runs inside the Alpine build root of tools/mesa/build.sh. Result: /build/stage (Mesa install tree plus the t_gputri
# measurement program) and /build/report.txt (what was built, read by tools/mesa/intelprobe.sh).
set -eu
VERSION=${1:?mesa version}
BUILD_DEPS="build-base linux-headers meson samurai python3 py3-mako py3-yaml py3-packaging py3-ply py3-cparser bison flex pkgconf libdrm-dev expat-dev zlib-dev zstd-dev wayland-dev wayland-protocols llvm-dev clang-dev clang-static llvm-static libclc-dev spirv-llvm-translator-dev spirv-tools-dev glslang vulkan-headers vulkan-loader-dev"
apk add --no-cache $BUILD_DEPS > /build/apk-add.log 2>&1 || { tail -5 /build/apk-add.log; exit 1; }
apk list --installed 2>/dev/null | sort > /build/apk-installed.txt
cd "/build/mesa-$VERSION"
export CFLAGS="-O2 -g0" CXXFLAGS="-O2 -g0"
COMMON="--prefix=/usr --libdir=lib --buildtype=release -Db_ndebug=true -Db_lto=false -Dvideo-codecs= -Dbuild-tests=false -Dintel-rt=disabled -Dgallium-rusticl=false -Dlibunwind=disabled -Dlmsensors=disabled -Dvalgrind=disabled"

# Intel's shader library is OpenCL C: mesa-clc (clang + LLVM) compiles it at build time only. Building the two compiler
# tools on their own keeps libLLVM (more than 100 MB) out of the package.
meson setup tools $COMMON -Dllvm=enabled -Dmesa-clc=enabled -Dinstall-mesa-clc=true -Dgallium-drivers= -Dvulkan-drivers= \
    -Dplatforms= -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dopengl=false -Dgles1=disabled -Dgles2=disabled \
    > /build/meson-tools-setup.log 2>&1 || { tail -40 /build/meson-tools-setup.log; exit 1; }
ninja -C tools src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 > /build/meson-tools-compile.log 2>&1 \
    || { tail -40 /build/meson-tools-compile.log; exit 1; }
install -m 755 tools/src/compiler/clc/mesa_clc tools/src/compiler/spirv/vtn_bindgen2 /usr/bin/

# One libgallium with every driver we ship: Mesa's loader picks by the DRM driver name of the render node
# (i915 -> iris/anv, virtio_gpu -> virgl, none -> softpipe), so no launcher has to name a driver.
meson setup output $COMMON \
    -Dplatforms=wayland \
    -Dgallium-drivers=virgl,softpipe,iris,zink -Dvulkan-drivers=intel -Dvulkan-layers= \
    -Dllvm=disabled -Dmesa-clc=system -Dspirv-tools=disabled -Dgallium-va=disabled -Dgallium-extra-hud=false \
    -Dgbm=enabled -Dglx=disabled -Dglvnd=disabled -Dopengl=true -Dgles1=disabled -Dgles2=enabled -Degl=enabled \
    -Dshader-cache=enabled -Dzstd=enabled -Dexpat=enabled -Dxmlconfig=enabled -Dallow-kcmp=enabled \
    > /build/meson-setup.log 2>&1 || { tail -40 /build/meson-setup.log; exit 1; }
meson configure --no-pager output > /build/meson-config.txt 2>&1
meson compile -C output > /build/meson-compile.log 2>&1 || { tail -40 /build/meson-compile.log; exit 1; }
DESTDIR=/build/stage meson install --no-rebuild --strip -C output > /build/meson-install.log 2>&1 || { tail -20 /build/meson-install.log; exit 1; }

sh /build/gputri/build.sh /build/stage/usr/bin/t_gputri gl /build/stage/usr
strip /build/stage/usr/bin/t_gputri

{
    for lib in output/src/intel/vulkan/libvulkan_intel.so $(find output -name 'libgallium*.so' | sort); do
        echo "lib $lib $(stat -c %s "$lib")"
        readelf -d "$lib" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/needed \1/p'
    done
    echo "icd_entry $(nm -D --defined-only output/src/intel/vulkan/libvulkan_intel.so | grep -c ' vk_icdGetInstanceProcAddr$')"
    echo "iris_objects $(find output -path '*drivers/iris*' -name '*.o' | wc -l)"
    echo "anv_objects $(find output -path '*intel/vulkan*' -name '*.o' | wc -l)"
    echo "done"
} > /build/report.txt
echo "MESABUILD inner ok"
