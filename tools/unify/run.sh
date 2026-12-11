#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate unify: code outside the one central system (fUi for UI, shared libs elsewhere) may only shrink.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin unify
pass=0
fail=0
ok() { pass=$((pass + 1)); echo "OK   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }

work="$(mktemp -d)"
trap 'rm -rf "$work"; summary_guard' EXIT

if python3 -I tools/unify/count.py --check > "$work/real.log"; then
    ok "unify metrics within baseline ($(grep -c '^OK' "$work/real.log") at baseline, $(grep -c '^STALE' "$work/real.log") stale)"
else
    bad "unify metrics grew"
    grep -E '^FAIL' "$work/real.log"
fi
grep -E '^STALE' "$work/real.log"

if python3 -I tools/unify/count.py --selftest > "$work/self.log"; then
    ok "counter-proofs: every planted sample is counted, clean files are not ($(grep -c '^OK' "$work/self.log"))"
else
    bad "counter-proofs"
    grep -E '^FAIL' "$work/self.log"
fi

cp -r tools/unify "$work/unify"
python3 -I -c 'import json,sys; p=sys.argv[1]; b=json.load(open(p)); b["ui_layer_importers"] -= 1; json.dump(b, open(p, "w"))' \
    "$work/unify/baseline.json"
if python3 -I "$work/unify/count.py" --check > /dev/null; then
    bad "counter-proof: a metric one above its baseline passed the check"
else
    ok "counter-proof: a metric one above its baseline fails the check"
fi

summary_emit "$pass" "$fail" 3
