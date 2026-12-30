#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/hwbench.sh DEVICE -- frame times of bench.h on an OrientOS device over the bridge: own driver (GPU only) against Mesa.
#   The two take turns three times and the best round counts.
set -euo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
DEVICE=${1:?device}
ON_DEVICE=/tmp/hwbench
python3 - "$DEVICE" <<'EOF' || { echo "$DEVICE is offline"; exit 1; }
import sys
sys.path.insert(0, "tools/qa/hw_walk")
from bridge import Bridge
sys.exit(not Bridge(device=sys.argv[1]).online())
EOF
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
FIRNLIB="$PWD/lib" "$FIRNC" --shared --opt-level=release-fast -o "$D/libvulkan.so.1" lib/vulkan/libvulkan.fi > "$D/build.log" 2>&1 & library=$!
mkdir "$D/inc"; ln -s /usr/include/vulkan /usr/include/vk_video "$D/inc/"
musl-gcc -O1 -DDRAW_BENCH -I"$D/inc" -o "$D/bench" tools/vulkan/draw.c
bash tools/vulkan/shaders.sh "$D/spv"
wait $library
# No counting loop: $((i+1)) never ended in the shell of the device and blocked the bridge.
cat > "$D/rounds.sh" <<EOF
for round in 1 2 3; do
echo driver own
OSUM_VULKAN=gpu $ON_DEVICE.bench $ON_DEVICE.so 0 - /tmp
echo driver mesa
$ON_DEVICE.bench /usr/lib/libvulkan.so.1 1 - /tmp
done
EOF
push() { python3 tools/qa/hw_walk/push.py "$DEVICE" "$1" "$2" > /dev/null; }
push "$D/bench" $ON_DEVICE.bench
push "$D/libvulkan.so.1" $ON_DEVICE.so
push "$D/rounds.sh" $ON_DEVICE.rounds
for shader in tri.vert tri.frag quad.vert quad.frag; do push "$D/spv/$shader.spv" "/tmp/$shader.spv"; done
python3 - "$DEVICE" "$ON_DEVICE" > "$D/log" <<'EOF'
import sys
sys.path.insert(0, "tools/qa/hw_walk")
from bridge import Bridge
print(Bridge(device=sys.argv[1]).run("/bin/sh %s.rounds" % sys.argv[2]).body)
EOF
# A driver that dies in between would only show up as missing or odd numbers.
[ "$(grep -c '^VK DONE bad=0' "$D/log")" = 6 ] || { cat "$D/log"; echo "a run did not finish, the numbers do not count"; exit 1; }
awk '/^driver/ { who = $2 } /^VK lost/ { print $3, who, "not on the GPU" | "sort -u" }
     /^VK bench/ { k = $3 " " who; if (!(k in best) || $4 + 0 < best[k] + 0) best[k] = $4 }
     END { for (k in best) print k, best[k] | "sort -u" }' "$D/log"
