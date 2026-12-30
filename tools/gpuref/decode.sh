#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpuref/decode.sh -- explains a job that lib/gpu/i915/trace.fi wrote, command by command, with Mesa's decoder.
#   tools/gpuref/decode.sh <file> [more files]      each answer goes to <file>.txt; exit 77 without the reference
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
cp "$here/decode.c" "$W"
# the decoder is not installed: compile and link like Mesa's own aubinator, with our file in its place
cat > "$W/build.sh" <<'S'
set -e
cd /build/mesa-*/output
like() { ninja -t commands "$1" | tail -1 | sed "s#src/intel/tools/aubinator.p/aubinator.c.o#/work/decode.o#g; s#../src/intel/tools/aubinator.c#/work/decode.c#; s#-o src/intel/tools/aubinator #-o /work/decode #; s#-MF [^ ]*#-MF /dev/null#"; }
eval "$(like src/intel/tools/aubinator.p/aubinator.c.o)"
eval "$(like src/intel/tools/aubinator)"
S
bash "$here/run.sh" "$W" bash /work/build.sh
for f in "$@"; do
    cp "$f" "$W/job"
    bash "$here/run.sh" "$W" /work/decode /work/job > "$f.txt"
done
