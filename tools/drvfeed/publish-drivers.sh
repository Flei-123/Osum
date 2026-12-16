#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build and stage (or publish) the signed OrientOS driver-store feed.
set -euo pipefail
cd "$(dirname "$0")/../.."

usage() {
    echo "usage: bash tools/drvfeed/publish-drivers.sh [--dry] [--dest DIR] [--seed PATH] [--version N]" >&2
    exit 2
}

DRY=0
DEST="${FEED_DIR:-/srv/store/osum/drivers}"
SEED="${DRVFEED_SEED:-}"
VERSION=1

while [ $# -gt 0 ]; do
    case "$1" in
        --dry) DRY=1; shift ;;
        --dest) DEST=$2; shift 2 ;;
        --seed) SEED=$2; shift 2 ;;
        --version) VERSION=$2; shift 2 ;;
        *) usage ;;
    esac
done

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Live packages must verify on release kernels, so they are signed with the release seed (r1423).
if [ "$DRY" = 1 ]; then
    PKG_SEED=$(python3 tools/module/signkey.py default-seed)
else
    PKG_SEED=$(python3 tools/module/signkey.py seed release)
fi
if [ -n "$SEED" ]; then
    CAT_SEED="$SEED"
elif [ "$DRY" = 1 ]; then
    CAT_SEED="$WORK/dry-catalog.seed"
    python3 -c 'import os, sys; sys.stdout.buffer.write(os.urandom(32))' > "$CAT_SEED"
else
    echo "publish-drivers: live publish requires --seed or DRVFEED_SEED" >&2
    exit 1
fi

bash tools/thc/build.sh "$WORK/pkgs" --version "$VERSION" --seed "$PKG_SEED"

STAGE="$WORK/feed"
mkdir -p "$STAGE"
python3 tools/drvfeed/mkfeed.py "$STAGE" \
    --seed "$CAT_SEED" \
    --pkg "$WORK/pkgs/intelthc" \
    --title "intelthc=Intel THC Touchscreen & Stylus"

python3 - "$STAGE" "$CAT_SEED" <<'PY'
import hashlib, os, sys
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

stage, seed_path = sys.argv[1], sys.argv[2]
raw = open(os.path.join(stage, "drivers.tsv"), "rb").read()
sig = open(os.path.join(stage, "drivers.tsv.sig"), "rb").read()
pub = Ed25519PrivateKey.from_private_bytes(open(seed_path, "rb").read()).public_key()
pub.verify(sig, raw)

lines = raw.decode().splitlines()
assert lines[0] == "OSUM-DRIVERS 1", f"unexpected header: {lines[0]!r}"
bundles = 0
matches = 0
for line in lines[1:]:
    cols = line.split("\t")
    if cols[0] == "D":
        size = int(cols[4])
        want = cols[5]
        fname = cols[6]
        blob = open(os.path.join(stage, fname), "rb").read()
        assert len(blob) == size, f"size mismatch for {fname}"
        assert hashlib.sha256(blob).hexdigest() == want, f"sha256 mismatch for {fname}"
        bundles += 1
    elif cols[0] == "M":
        matches += 1
assert bundles >= 1 and matches >= 8, f"expected >=1 bundle and >=8 matches, got {bundles}/{matches}"
print(f"publish-drivers: verified catalog sig=ok bundles={bundles} matches={matches}")
PY

if [ "$DRY" = 1 ]; then
    echo "publish-drivers: DRY-RUN target=$DEST (untouched)"
    ls -la "$STAGE"
    cat "$STAGE/drivers.tsv"
    exit 0
fi

mkdir -p "$DEST"
install -m 0644 "$STAGE"/drv-*.drv "$DEST/"
install -m 0644 "$STAGE/drivers.tsv" "$STAGE/drivers.tsv.sig" "$DEST/"
echo "publish-drivers: published to $DEST"

# Devices run `ota fetch <name>` against the `source=` of /etc/ota.conf (osum/aktuell), not against osum/drivers:
# without these links `drvfeed refresh` on a real device gets 404 for drivers.tsv.
SOURCE_DIR="${FEED_SOURCE_DIR:-/srv/store/osum/aktuell}"
if [ -d "$SOURCE_DIR" ] && [ "$(realpath "$DEST")" = "$(realpath "$SOURCE_DIR/../drivers")" ]; then
    for f in "$STAGE"/drv-*.drv "$STAGE/drivers.tsv" "$STAGE/drivers.tsv.sig"; do
        ln -sfn "../drivers/$(basename "$f")" "$SOURCE_DIR/$(basename "$f")"
    done
    echo "publish-drivers: linked into $SOURCE_DIR"
fi
