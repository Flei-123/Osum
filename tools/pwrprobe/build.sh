#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the release-signed pwrprobe driver package for a live device.
# usage: tools/pwrprobe/build.sh <outdir> [match]
#   match defaults to the AMD host bridge (pci 1022:1630), unclaimed on the Lenovo 21DL.
set -uo pipefail
cd "$(dirname "$0")/../.."

OUT=${1:-}
MATCH=${2:-pci 1022:1630}
if [[ -z $OUT ]]; then
    echo "usage: tools/pwrprobe/build.sh <outdir> [match]" >&2
    exit 1
fi

# Devices trust the release key only (see tools/module/README.md); a dev-signed package is refused.
OSUM_MODULE_SEED=${OSUM_MODULE_SEED:-$(python3 tools/module/signkey.py seed release)}
export OSUM_MODULE_SEED

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"

bash tools/module/build.sh "$WORK/pwrprobe.omod" --source module/store/pwrprobe.fi --name pwrprobe --abi 1 || exit 1
python3 tools/drvstore/mkpkg.py build "$OUT" --module "$WORK/pwrprobe.omod" --name pwrprobe --match "$MATCH" || exit 1
python3 tools/drvstore/mkpkg.py check "$OUT/pwrprobe" || exit 1
