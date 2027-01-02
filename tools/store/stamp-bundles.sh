#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: tools/store/stamp-bundles.sh <apps-dir>
# Gives the preinstalled bundles in a staged copy of assets/apps the release version their Store
# packages get (bundle_version). Without it the image keeps `1.0.0` and any old package looks newer.
set -euo pipefail
DEST=${1:?usage: stamp-bundles.sh <apps-dir>}
DEST=$(cd "$DEST" && pwd)
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/store/bundlelib.sh
for app in $(preinstalled_apps); do
    info=$DEST/$app.osp/INFO
    [ -f "$info" ] || { echo "stamp-bundles: $info missing" >&2; exit 1; }
    stamp_info "$info" "$(bundle_version "$app")" "$info.stamped"
    mv "$info.stamped" "$info"
done
