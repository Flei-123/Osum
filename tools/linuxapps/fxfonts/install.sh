#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/fxfonts/install.sh <root> -- put Osum Sans into a Linux app root (/usr/share/fonts/osum-sans,
# /etc/fonts/local.conf) so fontconfig clients such as Firefox use it. Called by prep-firefox.sh before mkroot.
set -euo pipefail
ROOT=${1:?root dir}
REPO=$(cd "$(dirname "$0")/../../.." && pwd)
DEST=$ROOT/usr/share/fonts/osum-sans
mkdir -p "$DEST" "$ROOT/etc/fonts"
# file names follow the firnfont release names so fc-list shows the style
install -m 644 "$REPO/assets/src/OsumSans-Regular.ttf"  "$DEST/OsumSans-Regular.ttf"
install -m 644 "$REPO/assets/src/OsumSans-Semibold.ttf" "$DEST/OsumSans-Semibold.ttf"
install -m 644 "$(dirname "$0")/local.conf" "$ROOT/etc/fonts/local.conf"
