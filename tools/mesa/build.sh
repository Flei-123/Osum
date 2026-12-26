#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/mesa
OUT=${1:?output directory}
SOURCES=${MESA_SOURCES:-/root/fremdquellen}
MESA_VERSION=26.1.6
MESA_TARBALL=mesa-$MESA_VERSION.tar.xz
MESA_SHA256=5296b88a0f1e012e2cb9ada150a2bbadf728ca81e5a4fb2ab43c83a4d2158606
MESA_URLS="https://archive.mesa3d.org/$MESA_TARBALL https://mesa.freedesktop.org/archive/$MESA_TARBALL"
ROOTFS=alpine-minirootfs-3.24.2-x86_64.tar.gz
ROOTFS_SHA256=c5ca053cfe1d85c5b96dff8b9bc57045f7f184a30ffb6b65776409ca90388677
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

fail() { echo "MESABUILD: $*" >&2; exit 1; }
hash_ok() { [ "$(sha256sum "$1" 2>/dev/null | cut -d' ' -f1)" = "$2" ]; }

fetch_mesa() {
    local url
    hash_ok "$SOURCES/$MESA_TARBALL" "$MESA_SHA256" && return 0
    for url in $MESA_URLS; do
        curl -fsS -m 600 -o "$W/$MESA_TARBALL" "$url" && hash_ok "$W/$MESA_TARBALL" "$MESA_SHA256" && { cp "$W/$MESA_TARBALL" "$SOURCES/$MESA_TARBALL"; return 0; }
    done
    return 1
}

prepare_root() {
    mkdir -p "$W/root/build"
    tar -xzf "$SOURCES/$ROOTFS" -C "$W/root" || fail "cannot unpack $ROOTFS"
    cp /etc/resolv.conf "$W/root/etc/resolv.conf"
    tar -xJf "$SOURCES/$MESA_TARBALL" -C "$W/root/build" || fail "cannot unpack $MESA_TARBALL"
    install -m 755 "$HERE/build-inner.sh" "$W/root/build/inner.sh"
    cp -r "$HERE/gputri" "$W/root/build/gputri" || fail "measurement program sources missing"
    cp tools/unterbau/t.h "$W/root/build/gputri/t.h" || fail "t.h missing"
}

run_in_root() {
    bwrap --bind "$W/root" / --dev /dev --proc /proc --unshare-pid --die-with-parent \
        --setenv HOME /root --setenv PATH /usr/sbin:/usr/bin:/sbin:/bin --setenv TMPDIR /tmp --chdir /build \
        /bin/sh /build/inner.sh "$MESA_VERSION"
}

collect() {
    local pkg=$OUT/mesa-$MESA_VERSION
    rm -rf "$pkg" && mkdir -p "$pkg"
    python3 -I "$HERE/collect.py" "$W/root" "$W/root/build/stage" "$W/root/build/mesa-$MESA_VERSION" "$pkg" || fail "collect failed"
    cp "$W"/root/build/{apk-installed.txt,meson-config.txt} "$pkg/" || fail "build logs missing"
    printf 'mesa %s sha256 %s\nrootfs %s sha256 %s\n' "$MESA_VERSION" "$MESA_SHA256" "$ROOTFS" "$ROOTFS_SHA256" > "$pkg/SOURCES.txt"
    echo "MESABUILD: $pkg"
}

mkdir -p "$OUT" "$SOURCES"
hash_ok "$SOURCES/$ROOTFS" "$ROOTFS_SHA256" || fail "$ROOTFS missing or hash differs"
fetch_mesa || fail "cannot fetch $MESA_TARBALL with the pinned hash"
prepare_root
run_in_root || fail "build in the Alpine root failed"
# MESA_REPORT: the gate tools/mesa/intelprobe.sh reads what the inner script built.
if [ -n "${MESA_REPORT:-}" ]; then
    cp "$W/root/build/report.txt" "$MESA_REPORT" || fail "inner script left no report"
fi
collect
