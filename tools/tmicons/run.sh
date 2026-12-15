#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/tmicons/run.sh -- task manager: processes without an app icon must not use up the icon slots.
#
#   bash tools/tmicons/run.sh [repo-root]
#
# tkhead.proc_icon keeps 24 picture slots. Before, every distinct process name took a slot, also names
# with no registry entry (services, shell parts); on a desktop with more than 24 such names the real
# apps found no free slot and showed no icon. Now a name with neither picture nor title goes to a
# separate miss list. Static check + compile of the module; the counter-proof is the old file.
set -uo pipefail
ROOT=${1:-$(cd "$(dirname "$0")/../.." && pwd)}
cd "$ROOT"
PASS=0; FAIL=0
ok()  { echo "  OK    $*"; PASS=$((PASS+1)); }
bad() { echo "  FAIL  $*"; FAIL=$((FAIL+1)); }

wired() { # <file>: a miss goes to the miss list and the slot is committed only afterwards
    local f=$1
    grep -q "miss_known(name)" "$f" && grep -q "miss_remember(name)" "$f" \
        && awk '/miss_remember\(name\)/{m=NR} /ico_used = ico_used \+ 1/{c=NR} END{exit !(m && c && m < c)}' "$f"
}

echo "== 1. proc_icon keeps misses out of the picture slots =="
wired kernel/user/taskmgr/tkhead.fi && ok "miss list wired before the slot commit" || bad "tkhead.proc_icon still spends a slot per name"

echo "== 2. counter-proof: the old tkhead.fi is red =="
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
git show "9a205c9a0:kernel/user/taskmgr/tkhead.fi" > "$T/old.fi" 2>/dev/null
[ -s "$T/old.fi" ] && { wired "$T/old.fi" && bad "counter-proof: old file passes" || ok "counter-proof: old file (one slot per name) is red"; } || bad "old file not found"

echo "== 3. module compiles =="
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$T" "$D"' EXIT
if bash tools/sync/build.sh "$D" 0 taskmgr > "$D/log" 2>&1; then ok "taskmgr builds"; else bad "taskmgr build"; grep -v '^warning' "$D/log" | tail -8; fi

echo "TMICONS: $PASS ok, $FAIL failed"
[ "$FAIL" -eq 0 ]
