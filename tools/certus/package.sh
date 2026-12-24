#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:?usage: package.sh <out.opk> [certus.elf]}
ELF=${2:-$(bash tools/lib/extprog.sh certus)}
[ -s "$ELF" ] || { echo "package: no Certus ELF" >&2; exit 1; }
OPK=$(python3 tools/lib/opkpfad.py)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bau"
cp "$ELF" "$WORK/bau/certus.elf"
python3 tools/k15/mksymbol.py pakete/certus "$WORK/bau/symbol" > /dev/null
python3 tools/sdk/osdk.py check pakete/certus/INFO --strict --system > /dev/null
cp pakete/certus/INFO "$WORK/INFO"
sed -e "s#bau/#$WORK/bau/#" -e "s#^datei=INFO INFO#datei=INFO $WORK/INFO#" pakete/certus/rezept > "$WORK/rezept"
python3 "$OPK" bauen "$WORK/rezept" -o "$OUT"
