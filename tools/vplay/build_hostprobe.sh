#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Usage: build_hostprobe.sh <out-dir>  -> <out-dir>/hostprobe (native Linux binary of the player's media core).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
. "$ROOT/tools/lib/firnenv.sh"
OUT=$1
mkdir -p "$OUT/src"
cp "$ROOT/tools/vplay/hostprobe.fi" "$OUT/src/"
# Imports resolve next to the root file first, so the player modules are linked there.
for m in "$ROOT"/kernel/user/*; do ln -sfn "$m" "$OUT/src/${m##*/}"; done
"$FIRNC" --profile=app "$OUT/src/hostprobe.fi" -o "$OUT/hostprobe"
