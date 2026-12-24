#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds xwayland-satellite and the gate's probe programs in a Debian 13 container (the libc of the guest runtime).
#   bash tools/x11/build.sh        prints the directory with the binaries; cached by the hash of the inputs
# Needs docker and network; run it through bin/heavy when it has to compile.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CACHE=${X11_CACHE:-$HOME/.cache/osum-x11}
value() { sed -n "s/^$1=//p" "$HERE/satellite.lock"; }

KEY=$(cat "$HERE/satellite.lock" "$HERE/build-in-container.sh" "$HERE/probe/clipprobe.c" | sha256sum | cut -c1-16)
OUT=$CACHE/$KEY
if [ -x "$OUT/xwayland-satellite" ] && [ -x "$OUT/clipprobe-gtk3" ]; then
    echo "$OUT"
    exit 0
fi
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/src" "$WORK/out" "$CACHE"
curl -sSfL --max-time 300 -o "$WORK/source.tar.gz" "$(value url)"
echo "$(value sha256)  $WORK/source.tar.gz" | sha256sum -c - >&2
tar -xzf "$WORK/source.tar.gz" -C "$WORK/src" --strip-components=1
docker run --rm -e OWNER="$(id -u):$(id -g)" -v "$WORK/src:/src:ro" -v "$HERE/probe:/probe:ro" -v "$WORK/out:/out" \
    -v "$HERE/build-in-container.sh:/build.sh:ro" "$(value image)" bash /build.sh >&2
cp "$WORK/src/LICENSE" "$WORK/out/LICENSE.xwayland-satellite"
rm -rf "$OUT"
mv "$WORK/out" "$OUT"
echo "$OUT"
