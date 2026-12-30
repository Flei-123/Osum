#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# build-ref.sh <git-ref> <BOOTX64.EFI>: osboot of an older commit for counter-proofs.
# Built with the Firn version that commit pinned: a newer compiler may reject its sources.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
REF=${1:?usage: build-ref.sh <git-ref> <BOOTX64.EFI>}
: "${2:?usage: build-ref.sh <git-ref> <BOOTX64.EFI>}"
OUT=$(realpath -m "$2")
TREE=$(mktemp -d)
trap 'rm -rf "$TREE"' EXIT
git -C "$ROOT" archive "$REF" boot lib firn.toolchain | tar -x -C "$TREE"
mkdir -p "$TREE/tools/bootloader" "$TREE/tools/lib" "$TREE/tools/kernel"
cp "$ROOT/tools/bootloader/build.sh" "$TREE/tools/bootloader/"
cp "$ROOT/tools/lib/firnenv.sh" "$TREE/tools/lib/"
cp "$ROOT/tools/kernel/firnc-cached.sh" "$ROOT/tools/kernel/buildcache.sh" "$TREE/tools/kernel/"
# The caller has sourced firnenv.sh for its own compiler; this tree resolves its own.
unset FIRNC FIRNC_REAL FIRNC0 FIRNC1 FIRN_VERSION
cd "$TREE"
bash tools/bootloader/build.sh "$OUT"
