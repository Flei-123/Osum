#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Every message key exists in every language and all texts fit into the pool of msg.fi: a text that finds
# no room is missing on the screen.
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
room=$(sed -n 's/^const VPOOL: u64 = \([0-9]*\).*/\1/p' kernel/user/msg.fi)
{ printf 'welcome.crash.what = '; head -c "$room" /dev/zero | tr '\0' x; echo; } >> "$T/tree/locale/de/messages"
python3 -I tools/i18nlint/check.py "$T/tree" > "$T/long.txt"
if grep -q "texts of all languages need" "$T/long.txt"; then ok "COUNTER-PROOF: $room bytes of text more are red"
else fail "COUNTER-PROOF: $room bytes of text more pass"; fi
exit $bad
