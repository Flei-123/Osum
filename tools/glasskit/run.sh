#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/glasskit/run.sh -- the fUi parts on glass, rendered on the Linux host, dark and light.
#   bash tools/glasskit/run.sh          (KEEP=<dir> keeps the two sheets)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh >/dev/null 2>&1
if [ -n "${KEEP:-}" ]; then OUT=$KEEP; mkdir -p "$OUT"; else OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
"$FIRNC" --profile=app tools/glasskit/render.fi -o "$OUT/render" > "$OUT/build.log" 2>&1 \
    || { echo "GLASSKIT: build failed"; grep -a -A3 '^error' "$OUT/build.log" | head -20; exit 1; }
failed=0
for mode in dark light; do
    echo "== $mode =="
    "$OUT/render" "$OUT/glass-$mode.png" "$mode" || { echo "  FAIL  render ($mode)"; failed=1; continue; }
    python3 -I tools/glasskit/check.py "$OUT/glass-$mode.png" || failed=1
done
[ "$failed" = 0 ] && echo "GLASSKIT: passed" || echo "GLASSKIT: FAILED"
exit "$failed"
