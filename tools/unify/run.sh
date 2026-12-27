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

# --diff judges only what a branch adds, so it works no matter how far the tree is from the baseline.
git init -q "$work/repo"
counter=$PWD/tools/unify/count.py
cd "$work/repo" || exit 1
mkdir -p tools/probe
printf 'klick 24,780\nwarte 8\nfoto one\n' > tools/probe/script.txt
git add -A && git commit -qm base
fork=$(git rev-parse HEAD)
guard() { # expected exit, label, new text of the probe script
    printf "$3" > tools/probe/script.txt
    python3 -I "$counter" --diff "$fork" > "$work/guard.log"
    [ $? = "$1" ] && ok "$2" || { bad "$2"; cat "$work/guard.log"; }
}
guard 1 "a new click on a fixed position stops the branch" 'klick 24,780\nwarte 8\nfoto one\nklick 30,20\n'
guard 1 "a new long wait without a reason stops the branch" 'klick 24,780\nwarte 8\nwarte 12\nfoto one\n'
guard 0 "a wait with a reason, an event and a click by name pass" \
    'klick 24,780\nwarte 8\nwarte 12 the lock timer is 10 s\nwarteauf ready || 30\nklickauf start\nfoto one\n'
guard 0 "changing an old line is not a new one" 'foto one\nklick 25,781\nwarte 9\n'

summary_emit "$pass" "$fail" 7
