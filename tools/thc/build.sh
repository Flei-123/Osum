#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the signed intelthc driver-store package and .drv bundle (module/store/intelthc.fi + lib/thc + lib/ipts).
set -euo pipefail
cd "$(dirname "$0")/../.."

usage() {
    echo "usage: bash tools/thc/build.sh <outdir> [--version N] [--rank N] [--seed PATH]" >&2
    exit 2
}

[ $# -ge 1 ] || usage
OUTDIR=$1; shift
VERSION=1
RANK=10
SEED=$(python3 tools/module/signkey.py default-seed)

while [ $# -gt 0 ]; do
    case "$1" in
        --version) VERSION=$2; shift 2 ;;
        --rank) RANK=$2; shift 2 ;;
        --seed) SEED=$2; shift 2 ;;
        *) usage ;;
    esac
done

mkdir -p "$OUTDIR"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

OMOD="$WORK/intelthc.omod"
bash tools/module/build.sh "$OMOD" --source module/store/intelthc.fi --libdir lib/thc --libdir lib/ipts --libdir module/store/thcmod --name intelthc --seed "$SEED"

python3 tools/drvstore/mkpkg.py build "$OUTDIR" \
    --name intelthc \
    --version "$VERSION" \
    --abi 1 \
    --rank "$RANK" \
    --tier native \
    --module "$OMOD" \
    --rights pci-cfg,mmio,dma,input \
    --seed "$SEED" \
    --match "pci 8086:a0d0:1414:0053" \
    --match "pci 8086:a0d0" \
    --match "pci 8086:a0d1" \
    --match "pci 8086:43d0" \
    --match "pci 8086:43d1" \
    --match "pci 8086:51d0" \
    --match "pci 8086:51d1" \
    --match "pci 8086:7ad8" >/dev/null

CHECK=$(python3 tools/drvstore/mkpkg.py check "$OUTDIR/intelthc" --seed "$SEED")
if [ "$CHECK" != "OK" ]; then
    echo "thc-build: package check failed: $CHECK" >&2
    exit 1
fi

BUNDLE="$OUTDIR/drv-intelthc-$VERSION.drv"
python3 tools/drvfeed/bundle.py pack "$OUTDIR/intelthc" "$BUNDLE"
echo "thc-build: ok pkg=$OUTDIR/intelthc bundle=$BUNDLE"
