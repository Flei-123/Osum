#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `ci`: the quick/rest split of tools/ci/select.py is consistent with the manifest (host-only, no QEMU).
set -u
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
SELECT="python3 -I tools/ci/select.py"
MANIFEST=tools/qa/gates.tsv

quick=$($SELECT quick) || { echo "CI: select.py quick failed"; exit 1; }
rest=$($SELECT rest) || { echo "CI: select.py rest failed"; exit 1; }
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
tr ',' '\n' <<<"$quick" | sort > "$D/quick"
tr ',' '\n' <<<"$rest" | sort > "$D/rest"

[ -s "$D/quick" ] && ok "quick stage is not empty" || bad "quick stage is empty"
[ -z "$(comm -12 "$D/quick" "$D/rest")" ] && ok "quick and rest do not overlap" || bad "quick and rest overlap"
[ -z "$(comm -23 "$D/quick" <(awk -F'\t' 'NR>1{print $1}' $MANIFEST | sort))" ] && ok "every quick gate is in the manifest" || bad "quick gate missing in the manifest"
grep -qx boot "$D/quick" && grep -qx productboot "$D/quick" && ok "active smoke rows are selected" || bad "smoke rows not selected"

printf 'kind\tname\tgate\tstatus\tnote\nsmoke\tx\tno-such-gate\tactive\t-\n' > "$D/stages"
CI_STAGES="$D/stages" $SELECT quick > /dev/null 2>&1 && bad "counter-proof: unknown gate in stages.tsv accepted" || ok "counter-proof: unknown gate in stages.tsv rejected"
echo "CI: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
