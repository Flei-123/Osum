#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
VERSION=${1:?mesa version}
GALLIUM_DRIVERS=${MESA_GALLIUM_DRIVERS:-virgl,softpipe}
BUILD_DEPS="build-base linux-headers meson samurai python3 py3-mako py3-yaml py3-packaging py3-ply py3-cparser bison flex pkgconf libdrm-dev expat-dev zlib-dev zstd-dev wayland-dev wayland-protocols"
apk add --no-cache $BUILD_DEPS > /build/apk-add.log 2>&1 || { tail -5 /build/apk-add.log; exit 1; }
apk list --installed 2>/dev/null | sort > /build/apk-installed.txt
cd "/build/mesa-$VERSION"
export CFLAGS="-O2 -g1" CXXFLAGS="-O2 -g1"
meson setup output \
    --prefix=/usr --libdir=lib --buildtype=release \
    -Db_ndebug=true -Db_lto=false \
    -Dplatforms=wayland \
    -Dgallium-drivers="$GALLIUM_DRIVERS" \
    -Dvulkan-drivers= -Dvulkan-layers= \
    -Dllvm=disabled -Dgallium-rusticl=false -Dintel-rt=disabled -Dspirv-tools=disabled \
    -Dgallium-va=disabled -Dgallium-extra-hud=false -Dvideo-codecs= \
    -Dgbm=enabled -Dglx=disabled -Dglvnd=disabled -Dopengl=true -Dgles1=disabled -Dgles2=enabled -Degl=enabled \
    -Dshader-cache=enabled -Dzstd=enabled -Dexpat=enabled -Dxmlconfig=enabled -Dallow-kcmp=enabled \
    -Dlibunwind=disabled -Dlmsensors=disabled -Dvalgrind=disabled -Dbuild-tests=false \
    -Ddri-drivers-path=/usr/lib/dri > /build/meson-setup.log 2>&1 || { tail -40 /build/meson-setup.log; exit 1; }
meson configure --no-pager output > /build/meson-config.txt 2>&1
meson compile -C output > /build/meson-compile.log 2>&1 || { tail -40 /build/meson-compile.log; exit 1; }
DESTDIR=/build/stage meson install --no-rebuild --strip -C output > /build/meson-install.log 2>&1 || { tail -20 /build/meson-install.log; exit 1; }
echo "MESABUILD inner ok"
