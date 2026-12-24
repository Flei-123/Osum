#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: tools/store/opk-feed-live.sh <package.opk> ["<note>"]
#   Puts one package into the device package feed (osum/aktuell): the new file replaces the
#   package of the same name, every other package of the current set stays. Devices read this
#   feed (signed INDEX), NOT apps.tsv, so a package that only reached the catalog is never offered.
#   Env: FEED_ROOT (default /srv/store/osum)  BUND / PASS_FILE (default /root/.secrets/osum-ota-*)
#        BACKUP_ROOT (default /root/orientstore/bau)
set -euo pipefail
cd "$(dirname "$0")/../.."
NEW=${1:?usage: opk-feed-live.sh <package.opk> [note]}
NOTE=${2:-}
FEED_ROOT=${FEED_ROOT:-/srv/store/osum}
BUND=${BUND:-/root/.secrets/osum-ota-bund.json}
PASS_FILE=${PASS_FILE:-/root/.secrets/osum-ota-pass.txt}
BACKUP_ROOT=${BACKUP_ROOT:-/root/orientstore/bau}
CURRENT=$FEED_ROOT/aktuell
PART_GLOB='*.tar.part[0-9][0-9][0-9]'
fail() { echo "opk-feed-live: $*" >&2; exit 1; }

[ -s "$NEW" ] || fail "package $NEW missing"
[ -d "$CURRENT" ] || fail "no current set at $CURRENT"
[ -s "$BUND" ] || fail "signing bundle $BUND missing"
export OSUM_SIGN_PASS=${OSUM_SIGN_PASS:-$(cat "$PASS_FILE")}

package_meta() { # <opk> -> "name version"
    python3 -c 'import sys; sys.path.insert(0, "tools/ota"); import publish; print(*publish.meta_aus_opk(sys.argv[1]))' "$1"
}
read -r NAME VERSION <<< "$(package_meta "$NEW")"
[ -n "$NAME" ] && [ -n "$VERSION" ] || fail "cannot read name/version from $NEW"

STAND=$(mktemp -d)
trap 'rm -rf "$STAND"' EXIT
# Same-name packages and their parts are dropped so the old version cannot win over the new one.
for f in "$CURRENT"/*.opk "$CURRENT"/$PART_GLOB; do
    [ -f "$f" ] || continue
    case "$f" in
        *.opk) read -r other _ <<< "$(package_meta "$f")"; [ "$other" != "$NAME" ] || continue ;;
        */"$NAME".tar.part*) continue ;;
    esac
    ln -s "$(readlink -f "$f")" "$STAND/$(basename "$f")"
done
ln -s "$(readlink -f "$NEW")" "$STAND/$NAME-$VERSION.opk"
# A split package brings its parts from next to the .opk.
PARTS=$(python3 -I tools/store/pkgmeta.py "$NEW" --parts "$(dirname "$NEW")") || fail "parts of $NAME are incomplete"
for part in $PARTS; do
    ln -s "$(readlink -f "$part")" "$STAND/$(basename "$part")"
done

BACKUP=$BACKUP_ROOT/live-backup-$(date +%Y%m%d-%H%M%S)-$NAME-feed
mkdir -p "$BACKUP"
cp -p "$FEED_ROOT/register.json" "$FEED_ROOT/journal.txt" "$FEED_ROOT/gesperrt.txt" "$BACKUP/"

python3 tools/ota/publish.py "$FEED_ROOT" --stand "$STAND" --bund "$BUND" \
    --notiz "${NOTE:-$NAME $VERSION as store package}"

LINE=$(awk -F'\t' -v n="$NAME" '$1==n' "$CURRENT/INDEX")
[ "$(printf '%s' "$LINE" | cut -f2)" = "$VERSION" ] || fail "INDEX shows '$LINE', wanted version $VERSION"
echo "opk-feed-live: $NAME $VERSION is in the device feed; backup $BACKUP"
