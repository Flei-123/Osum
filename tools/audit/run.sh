#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0
fail=0
ok() { pass=$((pass + 1)); echo "OK   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if python3 -I tools/audit/ratchet.py > "$work/real.log"; then
    ok "audit metrics within baseline ($(grep -c '^OK' "$work/real.log") metrics)"
else
    bad "audit metrics outside baseline"
    grep -E '^(FAIL|STALE)' "$work/real.log"
fi

mut="$work/mut"
mkdir -p "$mut/kernel/probe" "$mut/kernel/other"
git -C "$mut" init -q
printf 'profile kernel\nimport probe.big\nimport other.copy\n' > "$mut/kernel/kmain.fi"
python3 -I -c 'print("\n".join(["// filler"] * 401))' > "$mut/kernel/probe/big.fi"
body='fn same(a: u64) -> u64 {\n    let b: u64 = a + 1\n    let c: u64 = b + 2\n    let d: u64 = c + 3\n    let e: u64 = d + 4\n    let f: u64 = e + 5\n    return f\n}\n'
printf "$body" >> "$mut/kernel/probe/big.fi"
printf "$body" > "$mut/kernel/other/copy.fi"
printf 'var a: [u8; 9] = "/etc/foo\\0"\nvar b: [u8; 14] = "/etc/foo.conf\\0"\n' >> "$mut/kernel/other/copy.fi"
git -C "$mut" add -A
python3 -I tools/audit/metrics.py --root "$mut" > "$work/mut.json"

expect() {
    local key=$1 want=$2 got
    got=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$work/mut.json" "$key")
    if [ "$got" = "$want" ]; then
        ok "counter-proof: planted $key is counted ($got)"
    else
        bad "counter-proof: $key is $got, expected $want"
    fi
}
expect kernel_image_files_over_400 1
expect dup_clusters_kernel_image 1
expect settings_multi_store_topics 1
expect source_dirs_without_readme 3

echo "audit: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
