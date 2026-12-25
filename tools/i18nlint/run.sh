#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Every message key exists in every language and every text fits into the catalogue: msg.fi cuts a longer one off
# without a word, so a sentence ends in the middle or a dropdown loses its last entries.
set -u
cd "$(dirname "$0")/../.." || exit 2
T=$(mktemp -d) || exit 2
trap 'rm -rf "$T"' EXIT
bad=0
ok() { echo "  OK    $1"; }
fail() { echo "  FAIL  $1"; bad=1; }

if python3 -I tools/i18nlint/check.py > "$T/tree.txt"; then ok "$(tail -1 "$T/tree.txt")"
else fail "message tables"; grep '^FAIL' "$T/tree.txt"; fi

mkdir -p "$T/tree/kernel/user" "$T/tree/assets"
cp kernel/user/msg.fi "$T/tree/kernel/user/"
cp -r locale "$T/tree/"
cp -r assets/apps "$T/tree/assets/"
room=$(sed -n 's/^const VALW: u64 = \([0-9]*\).*/\1/p' kernel/user/msg.fi)
sed -i "s/^welcome\.crash\.what = .*/welcome.crash.what = $(printf 'x%.0s' $(seq "$room"))/" "$T/tree/locale/de/messages"
python3 -I tools/i18nlint/check.py "$T/tree" > "$T/long.txt"
if grep -q "text of welcome.crash.what too long" "$T/long.txt"; then ok "COUNTER-PROOF: a text of $room bytes is red"
else fail "COUNTER-PROOF: a text of $room bytes passes"; fi
exit $bad
