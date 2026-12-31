#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# build.sh OUT: the gate program, the two packages in OUT and the mkfs spec of the runtime.
set -euo pipefail
cd "$(dirname "$0")/../../.."
OUT=$1
mkdir -p "$OUT/tree" "$OUT/gen"
X=/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml
wayland-scanner client-header "$X" "$OUT/gen/xdg-shell-client-protocol.h"
wayland-scanner private-code "$X" "$OUT/gen/xdg-shell.c"
gcc -O2 -I"$OUT/gen" -Dmain=demo_main -c tools/wayland/wlclient.c -o "$OUT/gen/client.o"
gcc -O2 tools/foreignpkg/qemu/demo.c "$OUT/gen/client.o" "$OUT/gen/xdg-shell.c" -lwayland-client -o "$OUT/demo"
strip "$OUT/demo"
: > "$OUT/gen/no-seeds"
python3 -I tools/foreignapps/runtime/tree.py "$OUT/tree" --seeds "$OUT/gen/no-seeds"
python3 -I tools/foreignpkg/qemu/mkimage.py "$OUT" "$OUT/tree" "$OUT/demo"
