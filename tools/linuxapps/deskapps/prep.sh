#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/deskapps/prep.sh <workdir> [app.deb]... -- guest root for desktop apps: Alpine busybox + the shared
# glibc runtime + the pinned LibreOffice set (unless DESKAPPS_NO_OFFICE=1) + the given .deb files.
# <workdir>/run/spec.txt is what tools/linuxapps/guiapps-gate.sh boots.
set -euo pipefail
: "${1:?usage: prep.sh <workdir> [app.deb]...}"
WD=$(realpath -m "$1")
shift
REPO=$(cd "$(dirname "$0")/../../.." && pwd)
SET=$REPO/tools/linuxapps/lxstore/sets/libreoffice.tsv
. "$REPO/tools/linuxapps/glibcroot.sh"

[ -e "$WD/root" ] && { echo "prep: $WD/root exists already, remove it first" >&2; exit 1; }
mkdir -p "$WD/run"
glibc_root_alpine "$WD/root"
glibc_root_runtime "$WD" "$WD/root"
# The guest runs under QEMU user networking, whose resolver is not the one of this host.
echo "nameserver 10.0.2.3" > "$WD/root/etc/resolv.conf"
if [ -z "${DESKAPPS_NO_OFFICE:-}" ]; then
    python3 -I "$REPO/tools/linuxapps/lxstore/debset.py" stage "$SET" "$WD/office" --cache "$WD/debcache"
    cp -a "$WD/office/." "$WD/root/"
    rm -rf "$WD/office"
fi
for deb in "$@"; do dpkg-deb -x "$deb" "$WD/root"; done
glibc_root_spec "$WD/root" "$WD/run/spec.txt"
echo "prep: $WD/run/spec.txt ready"
