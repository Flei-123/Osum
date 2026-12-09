#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0; fail=0
. "${FIRN:-/root/firn}/tools/testkit/testkit.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

python3 -I tools/bootwords/gen.py --check && ok "docs/bootwords.md matches the kernel sources" || bad "docs/bootwords.md is stale: python3 tools/bootwords/gen.py"

count=$(grep -c '^| `' docs/bootwords.md)
[ "$count" -ge 600 ] && ok "doc lists $count words" || bad "doc lists only $count words"

for word in vfs nofs nokbd osum fastboot nonvmemany intelgpuback; do
    grep -q "^| \`$word\` " docs/bootwords.md && ok "word $word documented" || bad "word $word missing"
done

mkdir -p "$tmp/docs"
grep -v '^| `nonvmemany` ' docs/bootwords.md > "$tmp/docs/bootwords.md"
BOOTWORDS_DOC="$tmp/docs/bootwords.md" python3 -I tools/bootwords/gen.py --check && bad "counter-proof: doc without a word was accepted" || ok "counter-proof: doc without a word is rejected"

python3 -I tools/bootwords/check.py >"$tmp/lint.out" && ok "lint: no ad hoc word outside the ratchet list, every word has a reader, categories set" || bad "lint failed: $(head -3 "$tmp/lint.out")"

lint_mutant() {
    local name=$1 expect=$2
    BOOTWORDS_ROOT="$tmp/tree" python3 -I tools/bootwords/check.py >"$tmp/mutant.out" && bad "counter-proof: $name was accepted" || { grep -q "$expect" "$tmp/mutant.out" && ok "counter-proof: $name is rejected" || bad "counter-proof: $name failed for another reason: $(head -2 "$tmp/mutant.out")"; }
}

mkdir -p "$tmp/tree/tools"
cp -r kernel "$tmp/tree/kernel"
cp -r tools/bootwords "$tmp/tree/tools/bootwords"
printf 'const M_ZZNEWWORD: u64 = 99999\n' >> "$tmp/tree/kernel/lib/"modes/modeadhoc.fi
lint_mutant "new ad hoc word" "M_ZZNEWWORD is a new ad hoc boot word"
printf 'M_ZZNEWWORD\n' >> "$tmp/tree/tools/bootwords/adhoc.txt"
lint_mutant "listed ad hoc word without reader" "M_ZZNEWWORD has no reader"
cp kernel/lib/modes/modeadhoc.fi "$tmp/tree/kernel/lib/modes/modeadhoc.fi"
lint_mutant "stale ratchet entry" "M_ZZNEWWORD left modeadhoc.fi"
cp tools/bootwords/adhoc.txt "$tmp/tree/tools/bootwords/adhoc.txt"
sed -i 's/kind.FLAG | kind.CAT_FEATURE/kind.FLAG/' "$tmp/tree/kernel/lib/modes/words_net.fi"
lint_mutant "registry word without category" "needs exactly one category"
cp kernel/lib/modes/words_net.fi "$tmp/tree/kernel/lib/modes/words_net.fi"
sed -i 's/^M_ACPIEV\t.*//' "$tmp/tree/tools/bootwords/noreader.tsv"
lint_mutant "word without reader and without exception" "M_ACPIEV has no reader"
echo "BOOTWORDS: $pass passed, $fail failed"
[ $fail -eq 0 ]
