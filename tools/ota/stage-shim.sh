#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
EXTRA=${1:?usage: stage-shim.sh <extra-dir>}
SHIM_SRC=lib/alsa/libasound.fi
SHIM_DEST=usr/share/xfx/lib/libasound.so.2
[ -f "$SHIM_SRC" ] || { echo "stage-shim: $SHIM_SRC missing in this tree, nothing staged"; exit 0; }
. tools/lib/firnenv.sh
export FIRNLIB="$PWD/lib"
mkdir -p "$EXTRA/$(dirname "$SHIM_DEST")"
"$FIRNC" --shared -o "$EXTRA/$SHIM_DEST" "$SHIM_SRC"
[ -s "$EXTRA/$SHIM_DEST" ] || { echo "stage-shim: build produced no file" >&2; exit 1; }
echo "stage-shim: /$SHIM_DEST"
