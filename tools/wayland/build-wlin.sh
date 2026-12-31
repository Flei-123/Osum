#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/build-wlin.sh <work dir> -- builds the Wayland test client wlin.c into <work dir>/wlin (static musl, OrientOS layout).
# The one place that knows which protocols the client speaks; used by the gates waylandinput, waylandkill and waylandmany.
# Needs libwayland-client under WLBUILD (docs/RUNDE-WAYLAND.md 9). The compiler's words end up in <work dir>/wl.txt.
set -euo pipefail
work=${1:?work dir}
cd "$(dirname "$0")/../.."
WLB=${WLBUILD:-/root/wl-build}
WPX=/usr/share/wayland-protocols
GEN="$work/gen"
mkdir -p "$GEN"
sources=()
for xml in "$WPX/stable/viewporter/viewporter.xml" "$WPX/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml" \
    assets/wayland/cursor-shape-v1.xml assets/wayland/server-decoration.xml; do
    name=$(basename "$xml" .xml)
    wayland-scanner client-header "$xml" "$GEN/$name-client-protocol.h" 2>>"$work/gen.txt"
    wayland-scanner private-code "$xml" "$GEN/$name-protocol.c" 2>>"$work/gen.txt"
    sources+=("$GEN/$name-protocol.c")
done
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
    -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -I"$GEN" -o "$work/wlin" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/wlin.c \
    "$WLB/wayland-1.21.0/gen/xdg-shell-protocol.c" "${sources[@]}" \
    -L"$WLB/musl-root/lib" -lwayland-client -lffi 2>"$work/wl.txt"
