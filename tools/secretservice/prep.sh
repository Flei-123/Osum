#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/secretservice/prep.sh <workdir> -- guest root of the QEMU gate: Alpine busybox, the glibc runtime of this tree
# plus Debian's secret-tool, the same secret-tool a second time in another folder (app B), a hostile D-Bus client and an
# Electron app that uses safeStorage. Needs root, network or cache, gcc and the GLib headers.
set -euo pipefail
WD=$(realpath -m "${1:?usage: prep.sh <workdir>}")
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
. "$REPO/tools/linuxapps/glibcroot.sh"
. "$REPO/tools/xdgportal/electronroot.sh"
DEV_UID=1000
ELECTRON=usr/share/secdemo-electron

[ -e "$WD/root" ] && { echo "prep: $WD/root exists already, remove it first" >&2; exit 1; }
mkdir -p "$WD"
fetch_codium "$WD"
ROOTFS="$WD/root"
glibc_root_alpine "$ROOTFS"
printf 'tester:x:%s:%s:Tester:/home/tester:/bin/sh\n' "$DEV_UID" "$DEV_UID" >> "$ROOTFS/etc/passwd"
echo "tester:x:$DEV_UID:" >> "$ROOTFS/etc/group"
python3 -I "$REPO/tools/foreignapps/runtime/tree.py" "$WD/runtime" --seeds "$HERE/guest/packages.txt"
cp -a "$WD/runtime/." "$ROOTFS/"
rm -rf "$WD/runtime"
mkdir -p "$ROOTFS/opt/other" "$ROOTFS/home/tester"
cp "$ROOTFS/usr/bin/secret-tool" "$ROOTFS/opt/other/secret-tool"
# shellcheck disable=SC2046
gcc -O2 -Wall -o "$ROOTFS/opt/other/attacker" "$HERE/guest/attacker.c" $(pkg-config --cflags --libs gio-2.0)
install_electron "$WD" "$ROOTFS/$ELECTRON" "$HERE/guest/electron"
install_launch_config "$ROOTFS" secdemo codium \
    "/$ELECTRON/codium --no-sandbox --disable-gpu --ozone-platform=wayland --user-data-dir=/tmp/secdemo"
glibc_root_spec "$ROOTFS" "$WD/spec.txt"
echo "prep: $WD/spec.txt ready"
