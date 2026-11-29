#!/usr/bin/env bash
set -euo pipefail
REPO=${STORE_REPO:-/srv/store}
TOOLS=${STORE_TOOLS:-/root/orientstore/werkzeug}
OPK=${1:?usage: certus-opk-live.sh <certus.opk>}
BACKUP=/root/orientstore/bau/live-backup-$(date +%Y%m%d-%H%M%S)-certus-opk
mkdir -p "$BACKUP"
for f in apps.tsv apps.tsv.sig index.json index.json.sig entry.json entry.json.sig; do cp -p "$REPO/$f" "$BACKUP/$f"; done
cp -p "$TOOLS/unified_system/system_apps.json" "$TOOLS/compat.json" "$BACKUP/"
restore() {
    cp -p "$BACKUP"/apps.tsv "$BACKUP"/apps.tsv.sig "$BACKUP"/index.json "$BACKUP"/index.json.sig "$BACKUP"/entry.json "$BACKUP"/entry.json.sig "$REPO/"
    cp -p "$BACKUP/system_apps.json" "$TOOLS/unified_system/system_apps.json"
    cp -p "$BACKUP/compat.json" "$TOOLS/compat.json"
    echo "restored $BACKUP" >&2
}
trap 'rc=$?; [ $rc = 0 ] || restore' EXIT
export TOOLS
python3 - <<'E'
import json, os
p = os.environ["TOOLS"] + "/unified_system/system_apps.json"
d = json.load(open(p))
d["apps"].pop("com.fleitec.certus", None)
json.dump(d, open(p, "w"), indent=2, ensure_ascii=False)
q = os.environ["TOOLS"] + "/compat.json"
c = json.load(open(q))
old = c["apps"]["com.fleitec.certus"]["system"]
c["apps"]["com.fleitec.certus"] = {"opk": {
    "gate": "tools/certuspkg/run.sh",
    "level": "works",
    "limitations": [],
    "notes": {
        "de": "Gate grün (17/0): Store-Paket installiert Certus, Netzrecht ohne Rückfrage, Standardbrowser startet es (browserdef 13/0).",
        "en": "Gate green (17/0): Store package installs Certus, network right without a prompt, default browser starts it (browserdef 13/0).",
    },
    "tested_at": "2026-11-29",
    "tested_on": {"build": "main 1d1ba23fc + certus package", "device": "QEMU"},
}}
json.dump(c, open(q, "w"), indent=2, ensure_ascii=False)
E
python3 "$TOOLS/store" --repo "$REPO" add "$OPK" \
    --kurztext "Webbrowser, komplett in Firn geschrieben" \
    --langtext "Certus ist ein eigener Webbrowser mit eigener Render-Engine."
python3 "$TOOLS/store" --repo "$REPO" verify
echo "live ok, backup $BACKUP"
