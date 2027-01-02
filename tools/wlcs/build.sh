#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlcs/build.sh -- build WLCS and the integration module (docker, cached by content); prints the directory.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
KEY=$(cat tools/wlcs/build-in-container.sh tools/wlcs/integration/* assets/wayland/osum-test-control-v1.xml | sha256sum | cut -c1-16)
CACHE=${WLCS_CACHE:-/root/.cache/osum-wlcs}/$KEY
if [ ! -x "$CACHE/wlcs" ]; then
    mkdir -p "$CACHE.tmp"
    docker run --rm -v "$ROOT/tools/wlcs:/src:ro" -v "$ROOT/assets/wayland:/proto:ro" -v "$CACHE.tmp:/out" \
        debian:trixie sh /src/build-in-container.sh >&2
    rm -rf "$CACHE"
    mv "$CACHE.tmp" "$CACHE"
fi
echo "$CACHE"
