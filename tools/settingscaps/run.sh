#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingscaps/run.sh -- gate: a Settings control may only be operable when the device can do what it says.
#   bash tools/settingscaps/run.sh            (host only, ~1 min incl. the counter-proof on the old tree)
#   SETTINGSCAPS_OLD=<ref> ...                tree for the counter-proof (default origin/main); SETTINGSCAPS_NOCP=1 skips it
# 1. static: every manifest field has `needs <cap>` or `free`; every widget id is mapped or allowlisted (check.py)
# 2. preview: pages without hardware grey the expected controls WITH a reason text, pages with fake=all grey none
# 3. counter-proofs: planted mutants of the sources and the tree before this gate must turn 1 or 2 red
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
T=$(mktemp -d)
OLD=""
trap 'cd "$ROOT"; [ -n "$OLD" ] && git worktree remove --force "$OLD" >/dev/null 2>&1; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
CHECK="python3 -I tools/settingscaps/check.py"
PAGES=$(awk '!/^#/ && NF==3 {print $1}' tools/settingscaps/expect.txt | sort -n | uniq | tr '\n' ' ')

echo "== 1. static"
if $CHECK "$ROOT" > "$T/static.log" 2>&1; then ok "manifest fields and widget ids are classified"; else bad "static check"; cat "$T/static.log"; fi
cat "$T/static.log" | grep -v "FAIL\|SETTINGSCAPS-CHECK" 

echo "== 2. preview pages: no hardware vs fake=all"
render() { # <tree> <out> [fake]
    bash "$1/tools/settingspreview/run.sh" $PAGES ${3:+fake=$3} out="$2" > "$2.log" 2>&1
}
mkdir -p "$T/bare" "$T/full" "$T/pad"
render "$ROOT" "$T/bare" nonet || { bad "preview without hardware"; tail -3 "$T/bare.log"; }
render "$ROOT" "$T/full" all || { bad "preview with fake hardware"; tail -3 "$T/full.log"; }
render "$ROOT" "$T/pad" touchpad,mouse || { bad "preview with a touchpad only"; tail -3 "$T/pad.log"; }
if $CHECK "$ROOT" "$T/bare" "$T/full" "$T/pad" > "$T/dyn.log" 2>&1; then ok "greyed with reason without hardware, operable with fake hardware, nothing greyed on a laptop with a touchpad"; else bad "preview expectations"; cat "$T/dyn.log"; fi

echo "== 3. counter-proofs"
mutant() { # <name> <relative file> <sed expression> -> the static check must go red
    local d="$T/mut-$1"
    mkdir -p "$d/kernel/user/settings.d" "$d/kernel/user/settings" "$d/lib/shell" "$d/tools/settingscaps"
    for f in kernel/user/settings.d/builtin.settings kernel/user/settings/setids.fi kernel/user/settings/setcapin.fi \
        kernel/user/settings/setcapnet.fi kernel/user/settings/setcapsys.fi lib/shell/hwcaps.fi tools/settingscaps/free.txt tools/settingscaps/expect.txt; do
        cp "$f" "$d/$f"
    done
    sed -i "$3" "$d/$2"
    if $CHECK "$d" > "$d/out.log" 2>&1; then bad "mutant $1 stayed green"; else ok "mutant $1 is red"; fi
}
mutant field-without-needs kernel/user/settings.d/builtin.settings '0,/^needs /{/^needs /d}'
mutant unknown-cap kernel/user/settings.d/builtin.settings '0,/^needs /s/^needs .*/needs flux-capacitor/'
mutant unclassified-id kernel/user/settings/setids.fi '$a const K_PLANTED_NEW_CONTROL: u64 = 199'
mutant stale-allowlist tools/settingscaps/free.txt '$a K_NO_SUCH_WIDGET'
if [ "${SETTINGSCAPS_NOCP:-0}" != 1 ]; then
    REF=${SETTINGSCAPS_OLD:-origin/main}
    if git rev-parse --verify -q "$REF" > /dev/null; then
        OLD="$T/old"
        git worktree add --detach "$OLD" "$REF" > /dev/null 2>&1
        rm -rf "$OLD/tools/settingspreview" && cp -r tools/settingspreview "$OLD/tools/settingspreview"
        mkdir -p "$T/oldbare" "$T/oldfull"
        if render "$OLD" "$T/oldbare" nonet && render "$OLD" "$T/oldfull" all; then
            if $CHECK "$ROOT" "$T/oldbare" "$T/oldfull" > "$T/old.log" 2>&1; then bad "the tree before this change is green"; else ok "tree before this change ($REF) is red"; fi
        else
            bad "old tree did not render"; tail -3 "$T/oldbare.log"
        fi
    else
        echo "  SKIP  $REF not found"
    fi
fi
printf '\nSETTINGSCAPS: %d pass, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
