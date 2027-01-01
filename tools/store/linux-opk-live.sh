#!/usr/bin/env bash
# usage: linux-opk-live.sh <packages-dir> [note]
# Puts every Linux package of the directory live: first the catalog, then the signed feed.
# A device installs from the feed; the catalog must know the version before STORECAT accepts the feed.
set -euo pipefail
cd "$(dirname "$0")/../.."
REPO=${STORE_REPO:-/srv/store}
TOOLS=${STORE_TOOLS:-/root/orientstore/werkzeug}
PKG_DIR=${1:?usage: linux-opk-live.sh <packages-dir> [note]}
NOTE=${2:-Linux apps}
BACKUP=${BACKUP_ROOT:-/root/orientstore/bau}/live-backup-$(date +%Y%m%d-%H%M%S)-linux-opk
# paketzahl.letzte is the package count the signing tool refuses to fall below: left out, a restore blocks the next run.
CATALOG="apps.tsv apps.tsv.sig index.json index.json.sig entry.json entry.json.sig paketzahl.letzte"
META="compat.json unified_meta.json"
mkdir -p "$BACKUP"
for f in $CATALOG; do cp -p "$REPO/$f" "$BACKUP/$f"; done
for f in $META; do cp -p "$TOOLS/$f" "$BACKUP/$f"; done
restore() {
    for f in $CATALOG; do cp -p "$BACKUP/$f" "$REPO/$f"; done
    for f in $META; do cp -p "$BACKUP/$f" "$TOOLS/$f"; done
    echo "restored $BACKUP" >&2
}
trap 'rc=$?; [ $rc = 0 ] || restore' EXIT
python3 tools/linuxapps/lxstore/merge_catalog.py --target "$TOOLS/unified_meta.json" --compat "$TOOLS/compat.json"
for package in "$PKG_DIR"/*.opk; do
    python3 "$TOOLS/store" --repo "$REPO" add "$package" --ziel osum-linux-x86_64
done
python3 "$TOOLS/store" --repo "$REPO" verify
STAGE_NOTE=$NOTE bash tools/linuxapps/lxstore/stage_feed.sh "$PKG_DIR" --live
echo "live ok, backup $BACKUP"
