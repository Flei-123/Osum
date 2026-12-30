# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/hw.sh -- sourced by hwbench.sh and hwdraw.sh: builds the driver and draw.c for an OrientOS device and copies them there.
# Expects DEVICE and the empty folder D.
. tools/lib/firnenv.sh
ON_DEVICE=/tmp/hwvulkan

hw_online() {
    python3 - "$DEVICE" <<'EOF' || { echo "$DEVICE is offline"; exit 1; }
import sys
sys.path.insert(0, "tools/qa/hw_walk")
from bridge import Bridge
sys.exit(not Bridge(device=sys.argv[1]).online())
EOF
}

hw_push() { python3 tools/qa/hw_walk/push.py "$DEVICE" "$1" "$2" > /dev/null; }

hw_run() { # <command on the device> <seconds>
    python3 - "$DEVICE" "$@" <<'EOF'
import sys
sys.path.insert(0, "tools/qa/hw_walk")
from bridge import Bridge
print(Bridge(device=sys.argv[1]).run(sys.argv[2], timeout=int(sys.argv[3])).body)
EOF
}

hw_prepare() { # <flags for draw.c> <shader without .spv>...
    local flags=$1 library shader; shift
    FIRNLIB="$PWD/lib" "$FIRNC" --shared --opt-level=release-fast -o "$D/libvulkan.so.1" lib/vulkan/libvulkan.fi > "$D/build.log" 2>&1 & library=$!
    mkdir "$D/inc"; ln -s /usr/include/vulkan /usr/include/vk_video "$D/inc/"
    # shellcheck disable=SC2086 # no flag at all is fine
    musl-gcc -O1 $flags -I"$D/inc" -o "$D/draw" tools/vulkan/draw.c
    bash tools/vulkan/shaders.sh "$D/spv"
    wait "$library"
    hw_push "$D/draw" "$ON_DEVICE.draw"
    hw_push "$D/libvulkan.so.1" "$ON_DEVICE.so"
    [ $# -gt 0 ] || set -- $(cd "$D/spv" && ls ./*.spv | sed 's/^\.\///; s/\.spv$//')
    for shader in "$@"; do hw_push "$D/spv/$shader.spv" "/tmp/$shader.spv"; done
}
