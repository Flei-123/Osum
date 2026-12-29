#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/shaders.sh <out-dir> -- compiles every shader draw.c loads, as <name>.spv. The modules stay exactly as glslang writes
#   them: the driver must cope with what an application ships.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=$1
mkdir -p "$OUT"
for s in tools/vulkan/shaders/* tools/spirv/shaders/*.frag; do
    glslangValidator -V "$s" -o "$OUT/$(basename "$s").spv" > /dev/null
done
bash tools/vulkan/fuiconv.sh "$OUT"
