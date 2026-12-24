#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vscodium/prep.sh <workdir> -- guest root for the VSCodium gate: Alpine (busybox, bash, git) + the pinned
# glibc runtime of tools/foreignapps + the pinned VSCodium .deb, as a mkfs spec in <workdir>/spec.txt.
# Needs root (chroot), network and /root/fremdquellen/alpine-minirootfs-*.tar.gz. CODIUM_DEB=<file> skips the download.
set -euo pipefail
: "${1:?usage: prep.sh <workdir>}"
WD=$(realpath -m "$1")
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
. "$REPO/tools/linuxapps/glibcroot.sh"
CODIUM_VERSION=1.143.17232
CODIUM_SHA256=$(cut -d' ' -f1 "$HERE/codium.sha256")
CODIUM_DEB=${CODIUM_DEB:-$WD/dl/codium_${CODIUM_VERSION}_amd64.deb}
DEV_UID=1000

fetch_codium() {
    [ -r "$CODIUM_DEB" ] && return 0
    mkdir -p "$(dirname "$CODIUM_DEB")"
    curl -fsSL -o "$CODIUM_DEB" \
        "https://github.com/VSCodium/vscodium/releases/download/$CODIUM_VERSION/codium_${CODIUM_VERSION}_amd64.deb"
}

build_root() {
    glibc_root_alpine "$WD/root"
    timeout 900 chroot "$WD/root" /sbin/apk add --no-cache bash git > "$WD/apk.log" 2>&1 || { tail -3 "$WD/apk.log"; return 1; }
    echo "dev:x:$DEV_UID:$DEV_UID:Developer:/home/dev:/bin/bash" >> "$WD/root/etc/passwd"
    echo "dev:x:$DEV_UID:" >> "$WD/root/etc/group"
}

[ -e "$WD/root" ] && { echo "prep: $WD/root exists already, remove it first" >&2; exit 1; }
mkdir -p "$WD"
fetch_codium
echo "$CODIUM_SHA256  $CODIUM_DEB" | sha256sum -c --quiet
build_root
glibc_root_runtime "$WD" "$WD/root"
dpkg-deb -x "$CODIUM_DEB" "$WD/root"
glibc_root_spec "$WD/root" "$WD/spec.txt"
echo "prep: $WD/spec.txt ready"
