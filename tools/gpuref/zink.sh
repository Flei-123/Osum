#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpuref/zink.sh [dir [tests]] -- adds to the root of build.sh what tests OpenGL on top of our Vulkan driver: Mesa's translator Zink in the
#   version we ship, the conformance tests of OpenGL ES and OpenGL, and lavapipe as the yardstick. Nothing of it is shipped.
#   Run through heavy, about 15 minutes; `tests` builds only the tests. Afterwards tools/gpuref/gles.py runs tests.
set -euo pipefail
cd "$(dirname "$0")/../.."
DIR=${1:-${GPUREF:-/root/jarvis/data/gpuref}}
MESA=mesa-26.1.6
CTS_TAG=vulkan-cts-1.4.7.1
CTS_COMMIT=0d18b347943e5e843529a05c95220e27fe30c538
[ -d "$DIR/root/build/$MESA" ] || { echo "GPUREF: run tools/gpuref/build.sh first" >&2; exit 1; }
install -m 755 tools/gpuref/zink-inner.sh "$DIR/root/build/zink-inner.sh"
bwrap --bind "$DIR/root" / --dev /dev --proc /proc --unshare-pid --die-with-parent \
    --setenv HOME /root --setenv PATH /usr/sbin:/usr/bin:/sbin:/bin --setenv TMPDIR /tmp --chdir /build \
    /bin/bash /build/zink-inner.sh "$MESA" "$CTS_TAG" "$CTS_COMMIT" "${DEQP_JOBS:-24}" "${2:-all}"
echo "GPUREF: $DIR/root/opt/zink, $DIR/root/opt/gles"
