#!/bin/sh
# Builds a gpudesk program as a musl-linked dynamic binary, the only form that can load Mesa's libvulkan.
# usage: tools/gpudesk/build.sh <source.fi> <output>
# FIRNC / FIRNLIB pick the compiler; it needs the std.dynlib program-name fix (Firn 324d83fa8) and gpu.vk_dmabuf.
set -eu
[ $# -eq 2 ] || { echo "usage: $0 <source.fi> <output>" >&2; exit 2; }
: "${FIRNC:?set FIRNC to a firnc of Firn 0.1.6070 or newer}"
object=$(mktemp)
trap 'rm -f "$object"' EXIT
"$FIRNC" -c "$1" -o "$object"
ld -o "$2" "$object" -Ttext-segment=0x40100000 -z max-page-size=4096 \
    --dynamic-linker /lib/ld-musl-x86_64.so.1 /lib/x86_64-linux-gnu/libc.so.6
