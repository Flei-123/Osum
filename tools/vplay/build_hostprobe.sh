#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Usage: build_hostprobe.sh <out-dir> [root.fi [compiler flags...]]
# -> <out-dir>/<root name>: a native Linux binary over the player's media core (default root: hostprobe.fi).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
. "$ROOT/tools/lib/firnenv.sh"
OUT=$1
SRC=${2:-$ROOT/tools/vplay/hostprobe.fi}
shift $(($# < 2 ? $# : 2))
NAME=$(basename "$SRC" .fi)
mkdir -p "$OUT/src"
cp "$SRC" "$OUT/src/"
# Imports resolve next to the root file first, so the player modules are linked there.
for m in "$ROOT"/kernel/user/*; do ln -sfn "$m" "$OUT/src/${m##*/}"; done
"$FIRNC" --profile=app "$@" "$OUT/src/$NAME.fi" -o "$OUT/$NAME"
