#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# build.sh <output binary> gl|nogl [prefix of the EGL/GBM/GLES headers and libraries]
# nogl: Vulkan only, for hosts without GBM headers (gate gputri). Needs glslangValidator.
set -eu
OUT=${1:?output binary}
MODE=${2:?gl or nogl}
PREFIX=${3:-/usr}
SRC=$(cd "$(dirname "$0")" && pwd)
# The T-line helper is shared with the other guest probes.
T_HEADER=${T_HEADER:-$SRC/t.h}
[ -f "$T_HEADER" ] || T_HEADER=$SRC/../../unterbau/t.h
mkdir -p "$(dirname "$OUT")"
GEN=$(mktemp -d)
trap 'rm -rf "$GEN"' EXIT

for stage in vert frag; do
    glslangValidator -V --vn "tri_${stage}_spv" "$SRC/tri.$stage" -o "$GEN/tri_$stage.h" > "$GEN/glslang.log" \
        || { cat "$GEN/glslang.log"; exit 1; }
done
SOURCES="$SRC/main.c $SRC/scene.c $SRC/device.c $SRC/vk.c"
LIBS="-lvulkan -lm"
FLAGS="-O2 -Wall -Wextra -Werror -Wno-unused-function -I$SRC -I$GEN -I$(dirname "$T_HEADER") ${EXTRA_CFLAGS:-}"
if [ "$MODE" = gl ]; then
    SOURCES="$SOURCES $SRC/gl.c"
    # libEGL needs libgallium from the same directory: ld looks for indirect dependencies only through rpath-link.
    LIBS="-L$PREFIX/lib -Wl,-rpath-link,$PREFIX/lib -lEGL -lGLESv2 -lgbm $LIBS"
    FLAGS="$FLAGS -I$PREFIX/include"
else
    FLAGS="$FLAGS -DGPUTRI_NO_GL"
fi
# shellcheck disable=SC2086 # word splitting of the lists is wanted
${CC:-cc} $FLAGS -o "$OUT" $SOURCES $LIBS
