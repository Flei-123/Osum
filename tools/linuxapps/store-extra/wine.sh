#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Puts the files of the Wine package that no apk carries into ROOT and prints their paths (relative to ROOT).
set -uo pipefail
ROOT=${1:?prepared Alpine root with wine installed}
HERE=$(cd "$(dirname "$0")/.." && pwd)
TEMPLATE=/opt/pfx-template
LOGS=$(mktemp -d)
trap 'rm -rf "$LOGS"' EXIT
install -D -m 755 "$HERE/winerun.sh" "$ROOT/usr/bin/winerun" || exit 1
install -D -m 755 "$ROOT/bin/busybox" "$ROOT/usr/libexec/winerun/busybox" || exit 1
# A prebuilt prefix spares the device the first-start setup of Wine.
PREFIX_DEST=$TEMPLATE PREFIX_ROOT=$ROOT bash "$HERE/mkprefix.sh" "$LOGS" >&2 || { tail -5 "$LOGS/prefix.log" >&2; exit 1; }
echo usr/bin/winerun
echo usr/libexec/winerun/busybox
# Empty folders count: without the profile's Temp folder msiexec cannot unpack anything (exit code 91).
(cd "$ROOT" && find "${TEMPLATE#/}" \( -type f -o -type l -o -type d -empty \))
