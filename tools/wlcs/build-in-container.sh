#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Inside debian:trixie (the release of the guest's glibc runtime): build WLCS and the wayd integration module.
#   /src = this folder (read-only), /proto = assets/wayland (read-only), /out = result and cache
set -eu
WLCS_COMMIT=1f68639
export DEBIAN_FRONTEND=noninteractive
apt-get update -q >/dev/null
apt-get install -y -q --no-install-recommends ca-certificates git cmake make g++ pkg-config libgtest-dev libgmock-dev \
    libwayland-dev wayland-protocols libwayland-bin libboost-dev libxml2-utils linux-libc-dev >/dev/null
git clone -q https://github.com/canonical/wlcs.git /tmp/wlcs
cd /tmp/wlcs
git checkout -q "$WLCS_COMMIT"
# cmake >= 3.25 would pass the definition as "-D-DTEST_TIMEOUT_MULTIPLIER".
sed -i 's/COMPILE_DEFINITIONS -DTEST_TIMEOUT/COMPILE_DEFINITIONS TEST_TIMEOUT/' CMakeLists.txt
cmake -S . -B b -DWLCS_FATAL_COMPILE_WARNINGS=OFF -DCMAKE_BUILD_TYPE=Release -DWLCS_BUILD_ASAN=OFF \
    -DWLCS_BUILD_TSAN=OFF -DWLCS_BUILD_UBSAN=OFF >/dev/null
make -s -C b -j8 wlcs >/dev/null
strip b/wlcs
wayland-scanner client-header /proto/osum-test-control-v1.xml /tmp/osum-test-control-client.h
wayland-scanner private-code /proto/osum-test-control-v1.xml /tmp/osum-test-control.c
cc -shared -fPIC -O2 -Wall -Wextra -fvisibility=hidden -Iinclude -I/tmp /src/integration/*.c /tmp/osum-test-control.c \
    -lwayland-client -o /out/wayd_wlcs.so
cp b/wlcs /out/wlcs
# Everything the two binaries load that a plain glibc runtime may not have.
mkdir -p /out/lib
ldd /out/wlcs /out/wayd_wlcs.so | awk '$3 ~ /^\// { print $3 }' | sort -u | grep -vE '/(libc|libm|ld-linux[^/]*)\.so' \
    | while read -r lib; do cp -L "$lib" /out/lib/; done
