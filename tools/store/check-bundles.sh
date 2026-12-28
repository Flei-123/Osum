#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: tools/store/check-bundles.sh [<app> ...]
#   Release gate: after a publish, every preinstalled app (the Store apps of tools/pkginv/plan.tsv) must be in
#   the live device feed as a package whose `build=` equals what this checkout builds, and the INDEX
#   version must equal the version in the signed package meta. Exit 1 lists every mismatch.
#   Run it from the release step (tools/ota/publish-dev.sh) and by hand before a device test.
#   Env: FEED_ROOT (default /srv/store/osum)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
FEED_ROOT=${FEED_ROOT:-/srv/store/osum}
APPS=("$@")
. "$ROOT/tools/store/bundlelib.sh"
[ ${#APPS[@]} -gt 0 ] || mapfile -t APPS < <(store_apps)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

failures=0
mismatch() { echo "check-bundles: $*" >&2; failures=$((failures + 1)); }

for app in "${APPS[@]}"; do
    row=$(awk -F'\t' -v n="$app" '$1==n' "$FEED_ROOT/aktuell/INDEX")
    if [ -z "$row" ]; then
        mismatch "$app is not in the live feed INDEX"
        continue
    fi
    if ! bundle_build "$app" "$WORK"; then
        mismatch "$app does not build"
        continue
    fi
    built=$(bundle_content_sha "$app" "$WORK")
    live=$(live_package_build "$FEED_ROOT" "$app")
    index_version=$(echo "$row" | cut -f2)
    package_version=$(python3 "$ROOT/tools/store/pkgmeta.py" "$FEED_ROOT/aktuell/$(echo "$row" | cut -f5)" version)
    [ "$index_version" = "$package_version" ] || mismatch "$app INDEX version $index_version != package version $package_version"
    info_version=$(python3 "$ROOT/tools/store/pkgmeta.py" "$FEED_ROOT/aktuell/$(echo "$row" | cut -f5)" --info-version)
    [ "$info_version" = "$package_version" ] || mismatch "$app INFO version $info_version != package version $package_version (the image bundle would not be replaced)"
    if [ "$live" = "$built" ]; then
        echo "check-bundles: $app $index_version == build of HEAD (${built:0:12})"
    else
        mismatch "$app store build ${live:-none} != build of HEAD $built (run tools/store/publish-bundles.sh)"
    fi
done
[ "$failures" = 0 ] || exit 1
echo "check-bundles: ${#APPS[@]} app(s) match"
