# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/hw.sh -- sourced by hwbench.sh, hwdraw.sh and hwgl.sh: builds the driver, draw.c and its shaders for an OrientOS device and copies them there.
# Expects DEVICE and the empty folder D.
. tools/lib/firnenv.sh
ON_DEVICE=/tmp/hwvulkan

# One run per device at a time: two of them would share the GPU and the files in /tmp there. The lock lives outside $TMPDIR,
# which is private to every heavy run.
hw_claim() {
    exec {hw_lock}> "/tmp/osum-device-$DEVICE.lock"
    flock -n "$hw_lock" && return
    echo "$DEVICE is used by another run, waiting" >&2
    flock -w "${DEVICE_WAIT:-7200}" "$hw_lock" || { echo "$DEVICE is still in use" >&2; exit 1; }
}

hw_online() {
    hw_claim
    python3 - "$DEVICE" <<'EOF' || exit 1
import sys
sys.path.insert(0, "tools/qa/hw_walk")
from bridge import Bridge
try:
    online = Bridge(device=sys.argv[1]).online()
except RuntimeError as e:
    sys.exit(str(e))
sys.exit(None if online else sys.argv[1] + " is offline")
EOF
}

hw_push() { python3 tools/qa/hw_walk/push.py "$DEVICE" "$1" "$2" > /dev/null; }

hw_has() { # <path on the device>
    python3 - "$DEVICE" "$1" <<'EOF'
import sys
sys.path.insert(0, "tools/qa/hw_walk")
from bridge import Bridge
from push import exists
sys.exit(not exists(Bridge(device=sys.argv[1]), sys.argv[2]))
EOF
}

hw_run() { # <command on the device> <seconds>
    python3 - "$DEVICE" "$@" <<'EOF'
import sys
sys.path.insert(0, "tools/qa/hw_walk")
from bridge import Bridge
print(Bridge(device=sys.argv[1]).run(sys.argv[2], timeout=int(sys.argv[3])).body)
EOF
}

hw_library() { # DRIVER takes a finished one instead of building it
    if [ -n "${DRIVER:-}" ]; then cp "$DRIVER" "$D/libvulkan.so.1"; return; fi
    hw_build lib/vulkan/libvulkan.fi "$D/libvulkan.so.1"
}

hw_build() { # <source> <library>; without its private names it is a third smaller, and the way to the device is slow
    FIRNLIB="$PWD/lib" "$FIRNC" --shared --opt-level=release-fast -o "$2" "$1" > "$2.log" 2>&1
    strip --strip-unneeded "$2"
}

hw_prepare() { # <flags for draw.c>; the shaders end up in $ON_DEVICE.spv
    local flags=$1 library
    hw_library & library=$!
    mkdir "$D/inc"; ln -s /usr/include/vulkan /usr/include/vk_video "$D/inc/"
    # shellcheck disable=SC2086 # no flag at all is fine
    musl-gcc -O1 $flags -I"$D/inc" -o "$D/draw" tools/vulkan/draw.c
    bash tools/vulkan/shaders.sh "$D/spv"
    wait "$library"
    # one archive, because every file of its own costs seconds; the tar of the device only knows its own folder
    (cd "$D/spv" && tar --format=ustar -cf "$D/shaders.tar" ./*.spv)
    hw_push "$D/draw" "$ON_DEVICE.draw" &
    hw_push "$D/libvulkan.so.1" "$ON_DEVICE.so" &
    hw_push "$D/shaders.tar" "$ON_DEVICE.tar"
    hw_run "/bin/mkdir $ON_DEVICE.spv" 20 > /dev/null
    hw_run "/bin/sh -c \"cd $ON_DEVICE.spv && /bin/tar -xf $ON_DEVICE.tar\"" 30 > /dev/null
    wait
}
