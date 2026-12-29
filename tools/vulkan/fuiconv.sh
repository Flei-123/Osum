#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/fuiconv.sh <out-dir> -- the real fUi GPU shaders (toolchain lib/fui/gpu_{vs,fs}.glsl, OpenGL ES) as Vulkan SPIR-V:
#   gpu.vert.spv and gpu.frag.spv. Only the declarations change, the code stays as it is and is not optimized.
set -euo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
OUT=$1
mkdir -p "$OUT"
conv() {
    sed -e 's/^#version 300 es/#version 450\nlayout(set = 0, binding = 0, std140) uniform P { vec2 u_size; vec2 u_srcsize; int u_nspot; vec4 u_spot[8]; vec4 u_shape[32]; };/' \
        -e '/^precision /d' -e '/^uniform vec2 u_size;/d' -e '/^uniform vec2 u_srcsize;/d' -e '/^uniform vec4 u_spot\[8\];/d' -e '/^uniform int u_nspot;/d' -e '/^uniform vec4 u_shape\[32\];/d' \
        -e 's/^uniform sampler2D u_atlas;/layout(set = 0, binding = 1) uniform sampler2D u_atlas;/' \
        -e 's/^uniform sampler2D u_stream;/layout(set = 0, binding = 2) uniform sampler2D u_stream;/' \
        -e 's/^uniform sampler2D u_src;/layout(set = 0, binding = 3) uniform sampler2D u_src;/' \
        -e 's/^flat \(in\|out\) vec4 v_c0;/layout(location = 0) flat \1 vec4 v_c0;/' \
        -e 's/^flat \(in\|out\) vec4 v_c1;/layout(location = 1) flat \1 vec4 v_c1;/' \
        -e 's/^flat \(in\|out\) vec4 v_g;/layout(location = 2) flat \1 vec4 v_g;/' \
        -e 's/^flat \(in\|out\) vec4 v_p;/layout(location = 3) flat \1 vec4 v_p;/' \
        -e 's/^flat \(in\|out\) vec4 v_t;/layout(location = 4) flat \1 vec4 v_t;/' \
        -e 's/^flat \(in\|out\) vec4 v_clip;/layout(location = 5) flat \1 vec4 v_clip;/' \
        -e 's/^flat \(in\|out\) vec4 v_k;/layout(location = 6) flat \1 vec4 v_k;/' \
        -e 's/^out vec4 o;/layout(location = 0) out vec4 o;/' "$1"
}
conv "$FIRN_TOOLCHAIN/lib/fui/gpu_vs.glsl" > "$OUT/gpu.vert"
conv "$FIRN_TOOLCHAIN/lib/fui/gpu_fs.glsl" > "$OUT/gpu.frag"
glslangValidator -V --target-env vulkan1.0 -o "$OUT/gpu.vert.spv" "$OUT/gpu.vert" > /dev/null
glslangValidator -V --target-env vulkan1.0 -o "$OUT/gpu.frag.spv" "$OUT/gpu.frag" > /dev/null
