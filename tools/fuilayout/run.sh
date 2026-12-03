#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
IMAGE=${1:?usage: run.sh <odb-image> (ODB=1 personal build)}
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
python3 -I tools/fuilayout/check.py --selftest || exit 1
python3 -I tools/fuilayout/radii.py --selftest || exit 1
python3 -I tools/fuilayout/radii.py || exit 1
for size in small mid; do
    python3 -I tools/fuilayout/drive.py "$IMAGE" "$OUT" "$size" | tee -a "$OUT/drive.log"
done
python3 -I tools/fuilayout/check.py "$OUT/small" "$OUT/mid"
