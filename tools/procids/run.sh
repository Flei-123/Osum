#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/procids/run.sh -- host gate: /proc node id ranges of pfnode.fi + pfreg.fi are collision-free (r1343),
# plus counter-proofs: each mutation that re-creates a known overlap must turn the check red.
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
NODE=kernel/fs/procfs/pfnode.fi
REG=kernel/fs/procfs/pfreg.fi
if python3 tools/procids/check.py > "$T/out" 2>&1; then
    ok "id ranges consistent"
else
    bad "id ranges: $(head -3 "$T/out" | tr '\n' ';')"
fi
mut() { # mut <label> <file: node|reg> <sed expression>
    cp "$NODE" "$T/node.fi"; cp "$REG" "$T/reg.fi"
    sed -i "$3" "$T/$2.fi"
    cmp -s "$T/node.fi" "$NODE" && cmp -s "$T/reg.fi" "$REG" && { bad "mutation $1 changed nothing"; return; }
    if python3 tools/procids/check.py "$T/node.fi" "$T/reg.fi" > /dev/null 2>&1; then
        bad "mutation $1 stayed green"
    else
        ok "mutation ($1) is red"
    fi
}
mut "TOP_FIRST overlaps G_LAST" reg 's/^const TOP_FIRST: u64 = [0-9]*/const TOP_FIRST: u64 = 56/'
mut "duplicate G_ id" node 's/^const G_SLEEP: u64 = [0-9]*/const G_SLEEP: u64 = 56/'
mut "duplicate top name" reg 's/\\x0acmdline\\x0a/\\x0afilesystems\\x0a/'
mut "TOP_COUNT off by one" reg 's/^const TOP_COUNT: u64 = \([0-9]*\)/const TOP_COUNT: u64 = 1\1/'
mut "SMAPS_SUB wrong" reg 's/^const SMAPS_SUB: u64 = [0-9]*/const SMAPS_SUB: u64 = 26/'
echo "PROCIDS: $pass passed, $fail failed"
[ "$fail" = 0 ]
