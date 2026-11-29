#!/usr/bin/env bash
set -euo pipefail
REPO=${STORE_REPO:-/srv/store}
TOOLS=${STORE_TOOLS:-/root/orientstore/werkzeug}
PKG_DIR=${1:?usage: linux-opk-live.sh <dir with firefox-1.opk foot-1.opk ...>}
BACKUP=${BACKUP_ROOT:-/root/orientstore/bau}/live-backup-$(date +%Y%m%d-%H%M%S)-linux-opk
mkdir -p "$BACKUP"
for f in apps.tsv apps.tsv.sig index.json index.json.sig entry.json entry.json.sig; do cp -p "$REPO/$f" "$BACKUP/$f"; done
cp -p "$TOOLS/unified_system/system_apps.json" "$TOOLS/compat.json" "$TOOLS/unified_meta.json" "$BACKUP/"
restore() {
    cp -p "$BACKUP"/apps.tsv "$BACKUP"/apps.tsv.sig "$BACKUP"/index.json "$BACKUP"/index.json.sig "$BACKUP"/entry.json "$BACKUP"/entry.json.sig "$REPO/"
    cp -p "$BACKUP/system_apps.json" "$TOOLS/unified_system/system_apps.json"
    cp -p "$BACKUP/compat.json" "$TOOLS/compat.json"
    cp -p "$BACKUP/unified_meta.json" "$TOOLS/unified_meta.json"
    echo "restored $BACKUP" >&2
}
trap 'rc=$?; [ $rc = 0 ] || restore' EXIT
export TOOLS
python3 - <<'E'
import json, os
tools = os.environ["TOOLS"]
path = tools + "/unified_system/system_apps.json"
doc = json.load(open(path))
doc["apps"].pop("com.fleitec.firefox", None)
json.dump(doc, open(path, "w"), indent=2, ensure_ascii=False)
path = tools + "/compat.json"
compat = json.load(open(path))
entry = compat["apps"]["com.fleitec.firefox"]
if "system" in entry:
    entry["opk"] = entry.pop("system")
json.dump(compat, open(path, "w"), indent=2, ensure_ascii=False)
E
python3 "$TOOLS/store" --repo "$REPO" add "$PKG_DIR/firefox-1.opk" --ziel osum-linux-x86_64 \
    --kurztext "Firefox-Browser unter OrientOS" \
    --langtext "Mozilla Firefox läuft über die Linux-Schicht von OrientOS. Das Paket lädt die Programmteile beim Installieren."
for app in foot mousepad galculator zathura; do
    python3 "$TOOLS/store" --repo "$REPO" add "$PKG_DIR/$app-1.opk" --ziel osum-linux-x86_64
done
python3 "$TOOLS/store" --repo "$REPO" verify
echo "live ok, backup $BACKUP"
