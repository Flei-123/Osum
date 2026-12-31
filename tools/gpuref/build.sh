#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpuref/build.sh [dir] -- builds the yardstick for the own Intel driver: Mesa's Vulkan driver for Intel (anv) with its simulated
#   GPU (drm-shim), batch decoder, EU assembler and disassembler, in a Debian root that stays in <dir>. Nothing of it is shipped.
#   Debian and not Alpine like the shipped Mesa: the simulated GPU replaces functions of glibc.
#   Run through heavy, about 15 minutes. Afterwards tools/gpuref/inside.sh starts programs in that root.
set -euo pipefail
cd "$(dirname "$0")/../.."
DIR=${1:-${GPUREF:-/root/jarvis/data/gpuref}}
SOURCES=${MESA_SOURCES:-/root/fremdquellen}
IMAGE=debian:trixie-slim
MESA=mesa-26.1.6
MESA_SHA256=5296b88a0f1e012e2cb9ada150a2bbadf728ca81e5a4fb2ab43c83a4d2158606
echo "$MESA_SHA256  $SOURCES/$MESA.tar.xz" | sha256sum -c --quiet
rm -rf "$DIR/root"
mkdir -p "$DIR/root/build"
docker pull -q "$IMAGE"
CONTAINER=$(docker create "$IMAGE" true)
trap 'docker rm -f "$CONTAINER" > /dev/null' EXIT
docker export "$CONTAINER" | tar -x -C "$DIR/root"
cp /etc/resolv.conf "$DIR/root/etc/resolv.conf"
tar -xJf "$SOURCES/$MESA.tar.xz" -C "$DIR/root/build"
install -m 755 tools/gpuref/build-inner.sh "$DIR/root/build/inner.sh"
bwrap --bind "$DIR/root" / --dev /dev --proc /proc --unshare-pid --die-with-parent \
    --setenv HOME /root --setenv PATH /usr/sbin:/usr/bin:/sbin:/bin --setenv TMPDIR /tmp --chdir /build /bin/bash /build/inner.sh "$MESA"
echo "GPUREF: $DIR/root"
