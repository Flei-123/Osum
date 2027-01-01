#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/cts.sh -- the cases of the Vulkan conformance tests that Nunatak passes (cts-passing.txt) must keep passing.
#   To take more of them in: tools/vulkan/cts.py LIBRARY CASES RESULTS, then add the cases with the verdict Pass.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ck() { if [ "$2" = ok ]; then pass=$((pass+1)); echo "  ok   $1"; else fail=$((fail+1)); echo "  FAIL $1"; fi; }
build() { FIRNLIB="$1" "$FIRNC" --shared --opt-level=release-fast -o "$2" "$1/vulkan/libvulkan.fi" > "$D/build.log" 2>&1; }
build "$PWD/lib" "$D/libvulkan.so.1" & ours=$!
cp -r lib "$D/lib"; sed -i 's/(\*r).element = inside(m, t, parse.const_word(m, known))/(*r).element = 0/' "$D/lib/spirv/ir/pointer.fi"
cmp -s lib/spirv/ir/pointer.fi "$D/lib/spirv/ir/pointer.fi" && ck "counter-proof: mutation applied" no
wait "$ours" && ck "the driver builds" ok || { ck "the driver builds" no; tail -n 5 "$D/build.log"; exit 1; }
build "$D/lib" "$D/mutant.so" && ck "counter-proof: mutant builds" ok || ck "counter-proof: mutant builds" no
CASES=tools/vulkan/cts-passing.txt
python3 -I tools/vulkan/cts.py "$D/libvulkan.so.1" "$CASES" "$D/results" > "$D/totals"
bad=$(grep -vc '^Pass' "$D/results")
[ -s "$D/results" ] && [ "$bad" = 0 ] && ck "all $(wc -l < "$CASES") cases pass" ok || { ck "$bad of $(wc -l < "$CASES") cases do not pass" no; grep -v '^Pass' "$D/results" | head -n 20 | cut -c1-220; }
grep 'instance_array' "$CASES" | head -n 20 > "$D/arrays"
python3 -I tools/vulkan/cts.py "$D/mutant.so" "$D/arrays" "$D/broken" > /dev/null
grep -q '^Fail' "$D/broken" && ck "counter-proof: elements of buffer arrays mixed up, cases fail" ok || ck "counter-proof: elements of buffer arrays mixed up, cases must fail" no
echo "VULKANCTS: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
