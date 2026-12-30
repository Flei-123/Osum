#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/hwdraw.sh DEVICE [CASE] -- every picture of draw.c drawn by the GPU of an OrientOS device (the CPU may not help) == lavapipe.
#   DEVICE is the id the bridge knows (osum-...), CASE a function of draw.c such as case_legacy.
#   Exit 1 when a picture differs or the GPU cannot draw it.
set -euo pipefail
cd "$(dirname "$0")/../.."
DEVICE=${1:?device}
ONLY=${2:+-DDRAW_ONLY=$2}
. tools/vulkan/hw.sh
hw_online
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
hw_prepare "$ONLY" &
prepared=$!
mkdir "$D/lvp" "$D/hw"
gcc -O1 $ONLY -o "$D/hostdraw" tools/vulkan/draw.c -ldl
wait "$prepared"
VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.x86_64.json "$D/hostdraw" libvulkan.so.1 1 "$D/lvp" "$D/spv" > "$D/lvp.log"
{
    echo "/bin/mkdir $ON_DEVICE.out"
    echo "OSUM_VULKAN=gpu $ON_DEVICE.draw $ON_DEVICE.so 0 $ON_DEVICE.out $ON_DEVICE.spv"
} > "$D/draw.sh"
hw_push "$D/draw.sh" "$ON_DEVICE.sh"
hw_run "/bin/sh $ON_DEVICE.sh" 60 > "$D/log"
python3 - "$DEVICE" "$ON_DEVICE.out" "$D" <<'EOF'
import os, sys
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, "tools/qa/hw_walk")
from bridge import Bridge
device, folder, work = sys.argv[1:]
def fetch(name):
    picture = Bridge(device=device).read(folder + "/" + name).text.encode("latin1")
    open(work + "/hw/" + name, "wb").write(picture)
with ThreadPoolExecutor(8) as pool:
    list(pool.map(fetch, sorted(os.listdir(work + "/lvp"))))
EOF
bad=0
for file in "$D"/lvp/*.rgba; do
    name=$(basename "$file" .rgba)
    if grep -q "^VK skip $name\$" "$D/log"; then echo "SKIP  $name: not offered"
    elif grep -q "^VK FAIL draw $name submits" "$D/log"; then echo "FAIL  $name: not on the GPU"; bad=1
    elif found=$(python3 -I tools/vulkan/cmp.py "$file" "$D/hw/$name.rgba" 0.5 4); then echo "OK    $name $found"
    else echo "FAIL  $name $found"; bad=1; fi
done
grep -q '^VK DONE' "$D/log" || { tail -n 5 "$D/log"; echo "FAIL  the client did not finish"; bad=1; }
exit $bad
