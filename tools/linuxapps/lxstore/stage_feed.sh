#!/usr/bin/env bash
# usage: stage_feed.sh <packages-dir> [--live]
# Without --live the signed feed copy is thrown away, unless STAGE_OUT=<dir> names a place to keep it.
set -euo pipefail
cd "$(dirname "$0")/../../.."
PKGS=${1:?packages dir}
LIVE_ROOT=${STORE_FEED_ROOT:-/srv/store/osum}
BUND=${OSUM_BUND:-/root/.secrets/osum-ota-bund.json}
PASS_FILE=${OSUM_PASS_FILE:-/root/.secrets/osum-ota-pass.txt}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/stand"
cp "$LIVE_ROOT"/aktuell/*.opk "$T/stand/"
# A feed offers one version per package: a new <name>-<version>.opk replaces whatever version of that name is live.
for new in "$PKGS"/*.opk; do
    base=${new##*/}
    rm -f "$T/stand/${base%-*}"-[0-9]*.opk
done
cp "$PKGS"/*.opk "$T/stand/"
for part in "$LIVE_ROOT"/aktuell/*.tar.part[0-9][0-9][0-9] "$PKGS"/*.tar.part[0-9][0-9][0-9]; do
    [ -f "$part" ] && cp "$part" "$T/stand/"
done
if [ "${2:-}" = "--live" ]; then
    OUT=$LIVE_ROOT
else
    OUT=${STAGE_OUT:-$T/out}; mkdir -p "$OUT"; cp "$LIVE_ROOT/register.json" "$OUT/"
    # publish.py links the signed catalog view from the parent of the feed root; without it the dry run is always red.
    cp "$LIVE_ROOT"/../apps.tsv "$LIVE_ROOT"/../apps.tsv.sig "$(dirname "$OUT")/"
fi
export OSUM_SIGN_PASS="$(head -1 "$PASS_FILE")" OSUM_ERSATZ_PASS="$(tail -1 "$PASS_FILE")"
python3 -I tools/ota/publish.py "$OUT" --stand "$T/stand" --bund "$BUND" --notiz "${STAGE_NOTE:-Linux apps}" < /dev/null
STORECAT_FEED="$OUT/aktuell" bash tools/storecat/run.sh
