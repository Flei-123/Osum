#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/xdgportal/prep.sh <workdir> -- guest root of the QEMU gate: Alpine busybox, the glibc runtime built from this
# tree, a GTK 3 test app and an Electron test app (the Electron binaries of the pinned VSCodium .deb with our own
# resources/app). Needs root, network or cache, gcc and the GTK 3 headers. CODIUM_DEB=<file> skips the download.
set -euo pipefail
: "${1:?usage: prep.sh <workdir>}"
WD=$(realpath -m "$1")
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
. "$REPO/tools/linuxapps/glibcroot.sh"
CODIUM_VERSION=1.143.17232
CODIUM_SHA256=$(cut -d' ' -f1 "$REPO/tools/vscodium/codium.sha256")
CODIUM_DEB=${CODIUM_DEB:-$WD/dl/codium_${CODIUM_VERSION}_amd64.deb}
DEV_UID=1000
ELECTRON=usr/share/xdgdemo-electron

fetch_codium() {
    [ -r "$CODIUM_DEB" ] && return 0
    mkdir -p "$(dirname "$CODIUM_DEB")"
    curl -fsSL -o "$CODIUM_DEB" \
        "https://github.com/VSCodium/vscodium/releases/download/$CODIUM_VERSION/codium_${CODIUM_VERSION}_amd64.deb"
}

# Only the Electron runtime of VSCodium: its own application (resources/app) is replaced by ours.
install_electron() { # <root>
    local tree="$WD/deb"
    rm -rf "$tree"
    dpkg-deb -x "$CODIUM_DEB" "$tree"
    rm -rf "$tree/usr/share/codium/resources/app" "$tree/usr/share/codium/bin"
    mkdir -p "$1/$ELECTRON"
    cp -a "$tree/usr/share/codium/." "$1/$ELECTRON/"
    mkdir -p "$1/$ELECTRON/resources/app"
    cp "$HERE/guest/electron/package.json" "$HERE/guest/electron/main.js" "$1/$ELECTRON/resources/app/"
    rm -rf "$tree"
}

# What `lxapp <name> start` reads: the package's lx.app and the two installed marks.
install_launch_config() { # <root> <name> <process> <command line>
    mkdir -p "$1/apps/$2.osp" "$1/usr/share/lx"
    printf 'exec=%s\ncheck=%s\nproc=%s\n' "$4" "${4%% *}" "$3" > "$1/apps/$2.osp/lx.app"
    echo installed > "$1/usr/share/lx/$2.installed"
    echo installed > "$1/usr/share/lx/linuxrt.installed"
}

[ -e "$WD/root" ] && { echo "prep: $WD/root exists already, remove it first" >&2; exit 1; }
mkdir -p "$WD"
fetch_codium
echo "$CODIUM_SHA256  $CODIUM_DEB" | sha256sum -c --quiet
ROOTFS="$WD/root"
glibc_root_alpine "$ROOTFS"
printf 'tester:x:%s:%s:Tester:/home/tester:/bin/sh\n' "$DEV_UID" "$DEV_UID" >> "$ROOTFS/etc/passwd"
echo "tester:x:$DEV_UID:" >> "$ROOTFS/etc/group"
glibc_root_runtime "$WD" "$ROOTFS"
mkdir -p "$ROOTFS/opt/xdgdemo" "$ROOTFS/home/tester"
# shellcheck disable=SC2046
gcc -O2 -Wall -o "$ROOTFS/opt/xdgdemo/gtkdemo" "$HERE/guest/gtkdemo.c" $(pkg-config --cflags --libs gtk+-3.0)
install_electron "$ROOTFS"
install_launch_config "$ROOTFS" gtkdemo gtkdemo "/opt/xdgdemo/gtkdemo"
install_launch_config "$ROOTFS" elecdemo codium \
    "/$ELECTRON/codium --no-sandbox --disable-gpu --ozone-platform=wayland --user-data-dir=/tmp/xdg-electron"
glibc_root_spec "$ROOTFS" "$WD/spec.txt"
echo "prep: $WD/spec.txt ready"
