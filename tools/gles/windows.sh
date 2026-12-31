#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gles/windows.sh FOLDER -- tests/windows.c with the libEGL.so.1 in FOLDER on a desktop nobody sees (weston), without a GPU. Then the
#   screen itself has to show the four colors of the last window the right way up. Exit 1 when something is wrong.
set -uo pipefail
cd "$(dirname "$0")/../.."
LIBRARY=$(realpath "${1:?folder}")
D=$(mktemp -d); desktop=; trap '[ -n "$desktop" ] && kill "$desktop" 2> /dev/null; wait; rm -rf "$D"' EXIT
PROTOCOL=/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml
export XDG_RUNTIME_DIR="$D/run" WAYLAND_DISPLAY=test OSUM_VULKAN=cpu
mkdir -m 700 "$XDG_RUNTIME_DIR"

wayland-scanner client-header "$PROTOCOL" "$D/xdg-shell.h" && wayland-scanner private-code "$PROTOCOL" "$D/xdg-shell.c" || exit 1
gcc -O1 -I"$D" -o "$D/windows" tools/gles/tests/windows.c "$D/xdg-shell.c" -L"$LIBRARY" -l:libEGL.so.1 -lwayland-client -lwayland-egl -Wl,--allow-shlib-undefined || exit 1

until_there() { for _ in $(seq 300); do eval "$1" && return 0; sleep 0.1; done; return 1; }
weston --backend=headless-backend.so --use-pixman --socket=test --width=800 --height=600 --debug --idle-time=0 > "$D/desktop.log" 2>&1 & desktop=$!
until_there '[ -S "$XDG_RUNTIME_DIR/test" ]' || { echo "weston does not start"; tail -n 5 "$D/desktop.log"; exit 1; }
LD_LIBRARY_PATH="$LIBRARY" timeout 60 "$D/windows" 6 > "$D/log" 2>&1 & program=$!
until_there 'grep -q "^windows:" "$D/log" || ! kill -0 $program 2> /dev/null'
sleep 1 # until the desktop has shown it
(cd "$D" && timeout 10 weston-screenshooter)
wait "$program"; result=$?
cat "$D/log"
python3 -I - "$D"/*.png <<'PYTHON' || result=1
import sys
from PIL import Image
screen = Image.open(sys.argv[1]).convert("RGB")
seen = [screen.getpixel(at) for at in ((100, 500), (700, 500), (100, 100), (700, 100))]
right = seen == [(255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 255)]
print("ok   the screen shows the window upright" if right else f"FAIL the screen shows {seen}")
sys.exit(not right)
PYTHON
exit "$result"
