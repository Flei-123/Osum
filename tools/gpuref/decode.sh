#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpuref/decode.sh -- explains a job that lib/gpu/i915/trace.fi wrote, command by command, with Mesa's decoder.
#   tools/gpuref/decode.sh <file> [more files]      each answer goes to <file>.txt; exit 77 without the reference
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
bash "$here/tool.sh" "$here/decode.c" "$W"
for f in "$@"; do
    cp "$f" "$W/job"
    bash "$here/inside.sh" "$W" /work/tool /work/job > "$f.txt"
done
