#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/bench.sh [rounds] [threads] -- frame times of bench.h at 1280x720: own driver against lavapipe (Mesa), on one core by default.
#   The two take turns and the best round counts, so other load on the machine disturbs both the same way.
set -euo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROUNDS=${1:-6}
THREADS=${2:-1}
LVP_THREADS=$THREADS
[ "$THREADS" -eq 1 ] && LVP_THREADS=0 # draws in the thread of the caller
LVP=/usr/share/vulkan/icd.d/lvp_icd.x86_64.json
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
FIRNLIB="$PWD/lib" "$FIRNC" --shared --opt-level=release-fast -o "$D/libvulkan.so.1" lib/vulkan/libvulkan.fi > "$D/build.log" 2>&1
gcc -O1 -DDRAW_BENCH -o "$D/bench" tools/vulkan/draw.c -ldl
bash tools/vulkan/shaders.sh "$D/spv"
for _ in $(seq "$ROUNDS"); do
    OSUM_VULKAN_THREADS=$THREADS "$D/bench" "$D/libvulkan.so.1" 0 - "$D/spv" | sed -n 's/^VK bench/own/p'
    VK_DRIVER_FILES=$LVP LP_NUM_THREADS=$LVP_THREADS "$D/bench" libvulkan.so.1 1 - "$D/spv" | sed -n 's/^VK bench/lavapipe/p'
done | awk '{ k = $2 " " $1; if (!(k in best) || $3 + 0 < best[k] + 0) best[k] = $3 } END { for (k in best) print k, best[k] }' | sort
