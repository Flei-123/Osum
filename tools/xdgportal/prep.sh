#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/xdgportal/prep.sh <workdir> -- guest root of the QEMU gate: Alpine busybox, the glibc runtime built from this
# tree, a GTK 3 test app and an Electron test app (the Electron binaries of the pinned VSCodium .deb with our own
# resources/app). Needs root, network or cache, gcc and the GTK 3 headers. CODIUM_DEB=<file> skips the download.
set -euo pipefail
WD=$(realpath -m "${1:?usage: prep.sh <workdir>}")
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
. "$REPO/tools/linuxapps/glibcroot.sh"
. "$HERE/electronroot.sh"
DEV_UID=1000
ELECTRON=usr/share/xdgdemo-electron

[ -e "$WD/root" ] && { echo "prep: $WD/root exists already, remove it first" >&2; exit 1; }
mkdir -p "$WD"
fetch_codium "$WD"
ROOTFS="$WD/root"
glibc_root_alpine "$ROOTFS"
printf 'tester:x:%s:%s:Tester:/home/tester:/bin/sh\n' "$DEV_UID" "$DEV_UID" >> "$ROOTFS/etc/passwd"
echo "tester:x:$DEV_UID:" >> "$ROOTFS/etc/group"
glibc_root_runtime "$WD" "$ROOTFS"
mkdir -p "$ROOTFS/opt/xdgdemo" "$ROOTFS/home/tester"
# shellcheck disable=SC2046
gcc -O2 -Wall -o "$ROOTFS/opt/xdgdemo/gtkdemo" "$HERE/guest/gtkdemo.c" $(pkg-config --cflags --libs gtk+-3.0)
install_electron "$WD" "$ROOTFS/$ELECTRON" "$HERE/guest/electron"
install_launch_config "$ROOTFS" gtkdemo gtkdemo "/opt/xdgdemo/gtkdemo"
install_launch_config "$ROOTFS" elecdemo codium \
    "/$ELECTRON/codium --no-sandbox --disable-gpu --ozone-platform=wayland --user-data-dir=/tmp/xdg-electron"
glibc_root_spec "$ROOTFS" "$WD/spec.txt"
echo "prep: $WD/spec.txt ready"
