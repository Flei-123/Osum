#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds a gpudesk program as a musl-linked dynamic binary, the only form that can load Mesa's libvulkan.
# usage: tools/gpudesk/build.sh <gpudesk|coherency> <output>
# Needs a Firn with gpu.vk_dmabuf and Vulkan compute (main 266f931dd or later), e.g. FIRN_VERSION=<that release>.
set -eu
[ $# -eq 2 ] || { echo "usage: $0 <gpudesk|coherency> <output>" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
. "$here/../lib/firnenv.sh"
[ -f "$FIRN_TOOLCHAIN/lib/gpu/vk_dmabuf.fi" ] || { echo "Firn $FIRN_VERSION_USED has no gpu.vk_dmabuf" >&2; exit 125; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/src"
"$here/stage.sh" "$here" "$work/src"
object=$work/program.o
FIRNLIB=$here/../../lib "$FIRNC0" -c "$work/src/$1.fi" -o "$object"
ld -o "$2" "$object" -Ttext-segment=0x40100000 -z max-page-size=4096 \
    --dynamic-linker /lib/ld-musl-x86_64.so.1 /lib/x86_64-linux-gnu/libc.so.6
