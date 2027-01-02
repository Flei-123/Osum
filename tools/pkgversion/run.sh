#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: one version rule for image apps and Store packages (a package never downgrades an app).
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
cp kernel/user/*.fi tools/pkgversion/oracle.fi "$D/"
FIRNLIB="$ROOT/lib" "$FIRNC" --profile=app "$D/oracle.fi" -o "$D/oracle"
"$D/oracle"

# The image must ship the same release version the Store packages get.
mkdir -p "$D/apps"
cp -r assets/apps/. "$D/apps/"
bash tools/store/stamp-bundles.sh "$D/apps"
. tools/store/bundlelib.sh
for app in $(preinstalled_apps); do
    [ "$(info_value "$D/apps/$app.osp/INFO" version)" = "$(bundle_version "$app")" ] \
        || { echo "  FAIL  $app is not stamped in the image"; exit 1; }
done
echo "  OK    preinstalled bundles carry the release version"
grep -q 'tools/store/stamp-bundles.sh' tools/usbimg/build.sh || { echo "  FAIL  the image build does not stamp"; exit 1; }
# Counter-proof against the old rule "another hash is an update".
grep -q 'feed_is_newer' kernel/user/opk/opkcat.fi || { echo "  FAIL  the catalog ignores versions"; exit 1; }
echo "  OK    the catalog compares versions"
