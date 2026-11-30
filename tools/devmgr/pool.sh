#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
POOL=$1
MODULE=$(mktemp -d)/edudemo.omod
trap 'rm -rf "$(dirname "$MODULE")"' EXIT
bash tools/module/build.sh "$MODULE" --quelle module/store/edudemo.fi > /dev/null 2>&1 || exit 1
python3 tools/drvstore/mkpkg.py build "$POOL" --module "$MODULE" --name edudemo --match "pci 1234:11e8" --rights mmio > /dev/null || exit 1
files="/lib/drivers/ /lib/driverpool/"
for p in $(ls "$POOL"); do
    files="$files /lib/driverpool/$p/"
    for f in $(ls "$POOL/$p"); do files="$files /lib/driverpool/$p/$f=$POOL/$p/$f"; done
done
echo "$files"
