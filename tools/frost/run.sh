#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/frost/run.sh -- the frosted backdrop of glass windows (lib/fui/frost.fi) on the Linux host:
# against a true Gaussian, the vector rows against the plain ones. Seconds, no machine.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
W=1420; H=884; SIGMA=46; SATURATION=435
"$FIRNC" --profile=app --opt-level=release-safe tools/frost/frost_main.fi -o "$D/frost" > "$D/build.log" 2>&1 \
    || { echo "FROST: build failed"; grep -a -A4 '^error' "$D/build.log" | head -20; exit 1; }
python3 -I tools/frost/check.py cut assets/wallpapers/lake.jpg "$D/in.bgra" 250 58 $W $H || exit 1
"$D/frost" "$D/in.bgra" $W $H $SIGMA $SATURATION "$D/out.bgra" | tee "$D/log"
python3 -I tools/frost/check.py judge "$D/in.bgra" "$D/out.bgra" $W $H $SIGMA $SATURATION | tee -a "$D/log"
if grep -q 'FAIL' "$D/log" || [ "$(grep -c 'OK' "$D/log")" != 3 ]; then echo "FROST: FAILED"; exit 1; fi
echo "FROST: passed"
