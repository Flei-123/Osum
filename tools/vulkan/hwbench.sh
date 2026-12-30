#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/hwbench.sh DEVICE -- frame times of bench.h on an OrientOS device over the bridge: own driver (GPU only) against Mesa.
#   The two take turns three times and the best round counts.
set -euo pipefail
cd "$(dirname "$0")/../.."
DEVICE=${1:?device}
. tools/vulkan/hw.sh
hw_online
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
hw_prepare -DDRAW_BENCH tri.vert tri.frag quad.vert quad.frag
# No counting loop: $((i+1)) never ended in the shell of the device and blocked the bridge.
cat > "$D/rounds.sh" <<EOF
for round in 1 2 3; do
echo driver own
OSUM_VULKAN=gpu $ON_DEVICE.draw $ON_DEVICE.so 0 - /tmp
echo driver mesa
$ON_DEVICE.draw /usr/lib/libvulkan.so.1 1 - /tmp
done
EOF
hw_push "$D/rounds.sh" "$ON_DEVICE.sh"
hw_run "/bin/sh $ON_DEVICE.sh" 90 > "$D/log"
# A driver that dies in between would only show up as missing or odd numbers.
[ "$(grep -c '^VK DONE bad=0' "$D/log")" = 6 ] || { cat "$D/log"; echo "a run did not finish, the numbers do not count"; exit 1; }
awk '/^driver/ { who = $2 } /^VK lost/ { print $3, who, "not on the GPU" | "sort -u" }
     /^VK bench/ { k = $3 " " who; if (!(k in best) || $4 + 0 < best[k] + 0) best[k] = $4 }
     END { for (k in best) print k, best[k] | "sort -u" }' "$D/log"
