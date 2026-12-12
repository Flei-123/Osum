#!/usr/bin/env bash
set -euo pipefail
REPO=${STORE_REPO:-/srv/store}
TOOLS=${STORE_TOOLS:-/root/orientstore/werkzeug}
OPK=${1:?usage: certus-opk-live.sh <certus.opk> <certuspkg.log> <browserdef.log>}
PKG_LOG=${2:?usage: certus-opk-live.sh <certus.opk> <certuspkg.log> <browserdef.log>}
BD_LOG=${3:?usage: certus-opk-live.sh <certus.opk> <certuspkg.log> <browserdef.log>}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)

# Only a green gate may touch the live store; the catalog note carries the real counts of these runs.
gate_passed() { # <log> <prefix>
    local line
    line=$(grep -a "^$2: " "$1" | tail -1)
    echo "$line" | grep -q ' 0 failed' || { echo "certus-opk-live: $2 not green (${line:-no summary}); live store untouched" >&2; exit 1; }
    echo "$line" | sed -n 's/^[A-Z]*: \([0-9]*\) passed.*/\1/p'
}
PKG_PASSED=$(gate_passed "$PKG_LOG" CERTUSPKG)
BD_PASSED=$(gate_passed "$BD_LOG" BROWSERDEF)
VERSION=$(sed -n 's/^version=//p' "$ROOT/pakete/certus/INFO")
[ -n "$VERSION" ] || { echo "certus-opk-live: no version in pakete/certus/INFO" >&2; exit 1; }
export PKG_PASSED BD_PASSED VERSION TESTED_AT=$(date +%F)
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
c["apps"]["com.fleitec.certus"] = {"opk": {
    "gate": "tools/certuspkg/run.sh",
    "level": "works",
    "limitations": [],
    "notes": {
        "de": f"Gate grün ({os.environ['PKG_PASSED']}/0): Store-Paket installiert Certus, Netzrecht ohne Rückfrage, Standardbrowser startet es (browserdef {os.environ['BD_PASSED']}/0).",
        "en": f"Gate green ({os.environ['PKG_PASSED']}/0): Store package installs Certus, network right without a prompt, default browser starts it (browserdef {os.environ['BD_PASSED']}/0).",
    },
    "tested_at": os.environ["TESTED_AT"],
    "tested_on": {"build": f"certus {os.environ['VERSION']} package", "device": "QEMU"},
}}
json.dump(c, open(q, "w"), indent=2, ensure_ascii=False)
E
python3 "$TOOLS/store" --repo "$REPO" add "$OPK" \
    --kurztext "Webbrowser, komplett in Firn geschrieben" \
    --langtext "Certus ist ein eigener Webbrowser mit eigener Render-Engine."
python3 "$TOOLS/store" --repo "$REPO" verify
# Devices install from the signed feed INDEX, not from the catalog: without this step the Store never offers the update.
bash "$ROOT/tools/store/opk-feed-live.sh" "$OPK" "Certus $VERSION as store package"
echo "live ok, backup $BACKUP"
