#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/shipcheck/run.sh -- every program the sources start is in the default image and so in the OTA feed.
# Host only, seconds. /bin/wasmhost was missing from every device for weeks because nothing checked this.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin SHIPCHECK
trap summary_guard EXIT
OUT=$(mktemp)
trap 'rm -f "$OUT"; summary_guard' EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

python3 -I tools/shipcheck/check.py > "$OUT" && ok "$(tail -1 "$OUT")" || { bad "unshipped programs"; cat "$OUT"; }
python3 -I tools/shipcheck/check.py --without wasmhost > "$OUT"
grep -q '^shipcheck: /bin/wasmhost is used' "$OUT" \
    && ok "counter-probe: an image list without wasmhost is red" || bad "counter-probe: missing wasmhost not noticed"
python3 -I tools/shipcheck/check.py --without opk > "$OUT"
grep -q '^shipcheck: /bin/opk is used' "$OUT" \
    && ok "counter-probe: a program started by name is red when unshipped" || bad "counter-probe: missing opk not noticed"

summary_emit "$pass" "$fail" 3
