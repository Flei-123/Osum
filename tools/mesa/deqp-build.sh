#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/mesa/deqp-build.sh OUT [gl|vk] -- builds the conformance tests of Khronos for musl: OpenGL ES 2 to 3.1 and glcts, or Vulkan.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/mesa
OUT=${1:?output directory}
API=${2:-gl}
SOURCES=${MESA_SOURCES:-/root/fremdquellen}
CTS_TAG=vulkan-cts-1.4.7.1
CTS_COMMIT=0d18b347943e5e843529a05c95220e27fe30c538
ROOTFS=alpine-minirootfs-3.24.2-x86_64.tar.gz
ROOTFS_SHA256=c5ca053cfe1d85c5b96dff8b9bc57045f7f184a30ffb6b65776409ca90388677
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

fail() { echo "DEQPBUILD: $*" >&2; exit 1; }

[ "$(sha256sum "$SOURCES/$ROOTFS" 2>/dev/null | cut -d' ' -f1)" = "$ROOTFS_SHA256" ] || fail "rootfs $ROOTFS missing or wrong hash in $SOURCES"
mkdir -p "$W/root/build" "$OUT"
tar -xzf "$SOURCES/$ROOTFS" -C "$W/root" || fail "cannot unpack rootfs"
cp /etc/resolv.conf "$W/root/etc/resolv.conf"
install -m 755 "$HERE/deqp-build-inner.sh" "$W/root/build/inner.sh"
install -m 644 "$HERE/glprobe.c" "$W/root/build/glprobe.c"
install -m 644 "$HERE/fbprobe.c" "$W/root/build/fbprobe.c"
bwrap --bind "$W/root" / --dev /dev --proc /proc --unshare-pid --die-with-parent \
    --setenv HOME /root --setenv PATH /usr/sbin:/usr/bin:/sbin:/bin --chdir /build \
    /bin/sh /build/inner.sh "$CTS_TAG" "$CTS_COMMIT" "${DEQP_JOBS:-8}" "$API" || fail "inner build failed"
rm -rf "$OUT/deqp" && mkdir -p "$OUT/deqp"
cp "$W/root/build/out/"* "$OUT/deqp/" 2>/dev/null
for data in "$W"/root/build/out/*/; do cp -r "$data" "$OUT/deqp/" || fail "data directories missing"; done
printf 'cts %s commit %s\nrootfs %s sha256 %s\n' "$CTS_TAG" "$CTS_COMMIT" "$ROOTFS" "$ROOTFS_SHA256" > "$OUT/deqp/SOURCES.txt"
echo "DEQPBUILD: $OUT/deqp"
