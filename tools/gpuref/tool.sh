#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpuref/tool.sh <source.c> <directory> -- builds a small program against Mesa's Intel libraries (decoder, isl, device info) as
#   <directory>/tool, to be started with inside.sh. Exit 77 without the reference.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
W=$2
cp "$1" "$W/tool.c"
# the libraries are not installed: compile and link like Mesa's own aubinator, with our file in its place
cat > "$W/build.sh" <<'S'
set -e
cd /build/mesa-*/output
like() { ninja -t commands "$1" | tail -1 | sed "s#src/intel/tools/aubinator.p/aubinator.c.o#/work/tool.o#g; s#../src/intel/tools/aubinator.c#/work/tool.c#; s#-o src/intel/tools/aubinator #-o /work/tool #; s#-MF [^ ]*#-MF /dev/null#"; }
eval "$(like src/intel/tools/aubinator.p/aubinator.c.o)"
eval "$(like src/intel/tools/aubinator)"
S
bash "$here/inside.sh" "$W" bash /work/build.sh
