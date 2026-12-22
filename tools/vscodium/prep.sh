#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vscodium/prep.sh <workdir> -- guest root for the VSCodium gate: Alpine (busybox, bash, git) + the pinned
# glibc runtime of tools/foreignapps + the pinned VSCodium .deb, as a mkfs spec in <workdir>/spec.txt.
# Needs root (chroot), network and /root/fremdquellen/alpine-minirootfs-*.tar.gz. CODIUM_DEB=<file> skips the download.
set -euo pipefail
WD=$(realpath -m "${1:?usage: prep.sh <workdir>}")
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
ALPINE_TAR=${ALPINE_TAR:-/root/fremdquellen/alpine-minirootfs-3.24.2-x86_64.tar.gz}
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
    mkdir -p "$WD/root"
    tar -xzf "$ALPINE_TAR" -C "$WD/root"
    cp /etc/resolv.conf "$WD/root/etc/resolv.conf"
    timeout 900 chroot "$WD/root" /sbin/apk add --no-cache bash git > "$WD/apk.log" 2>&1 || { tail -3 "$WD/apk.log"; return 1; }
    echo "dev:x:$DEV_UID:$DEV_UID:Developer:/home/dev:/bin/bash" >> "$WD/root/etc/passwd"
    echo "dev:x:$DEV_UID:" >> "$WD/root/etc/group"
}

add_runtime() {
    mkdir -p "$WD/runtime" "$WD/debcache"
    python3 -I - "$REPO" "$WD" <<'PY'
import sys
sys.path.insert(0, sys.argv[1] + "/tools/foreignapps/runtime")
import mkruntime
mkruntime.build_stage(sys.argv[2] + "/debcache", sys.argv[2] + "/runtime")
PY
    cp -a "$WD/runtime/." "$WD/root/"
}

[ -e "$WD/root" ] && { echo "prep: $WD/root exists already, remove it first" >&2; exit 1; }
mkdir -p "$WD"
fetch_codium
echo "$CODIUM_SHA256  $CODIUM_DEB" | sha256sum -c --quiet
build_root
add_runtime
dpkg-deb -x "$CODIUM_DEB" "$WD/root"
python3 -I "$REPO/tools/linuxapps/mkroot.py" "$WD/root" "$WD/spec.txt" --base --tree /usr/share --tree /usr/lib \
    --tree /usr/libexec --tree /usr/lib64 --tree /lib64
echo "prep: $WD/spec.txt ready"
