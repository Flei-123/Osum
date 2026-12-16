#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Host gate: verifies Settings widget ID registry uniqueness, non-overlapping spans,
# single-source placement in setids.fi, and kval[] bounds, plus 5 counter-proof mutants.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }

out=$(python3 -I tools/setids/check.py "$HERE" 2>&1)
rc=$?
if [ "$rc" = 0 ]; then
    ok "live tree: $out"
else
    bad "live tree failed: $out"
fi

clone_settings() {
    local dst=$1
    mkdir -p "$dst/kernel/user/settings"
    cp kernel/user/set*.fi "$dst/kernel/user/"
    cp kernel/user/settings/*.fi "$dst/kernel/user/settings/"
}

expect_red() {
    local name=$1 dir=$2 needle=$3
    local mout mrc
    mout=$(python3 -I tools/setids/check.py "$dir" 2>&1)
    mrc=$?
    if [ "$mrc" != 0 ] && printf '%s\n' "$mout" | grep -q -- "$needle"; then
        ok "counter-proof $name: rejected ($needle)"
    else
        bad "counter-proof $name: expected failure matching '$needle', got rc=$mrc out=$mout"
    fi
}

# Mutant 1: direct ID collision (like old K_POWER=154 vs K_TP_LOCK=154).
clone_settings "$T/m_dup"
sed -i 's/^const K_BT_POWER: u64 = .*/const K_BT_POWER: u64 = 154/' "$T/m_dup/kernel/user/settings/setids.fi"
expect_red "direct-collision" "$T/m_dup" "collision on ID 154"

# Mutant 2: range overlap (like old K_MIX_SLIDER0=1200 inside K_PKGF0=1000..1339).
clone_settings "$T/m_range"
sed -i 's/^const K_MIX_SLIDER0: u64 = .*/const K_MIX_SLIDER0: u64 = 1200/' "$T/m_range/kernel/user/settings/setids.fi"
expect_red "range-overlap" "$T/m_range" "collision on ID 1200"

# Mutant 3: stray const K_* defined outside setids.fi.
clone_settings "$T/m_stray"
printf '\nconst K_STRAY_TEST: u64 = 1999\n' >> "$T/m_stray/kernel/user/setbt.fi"
expect_red "stray-const" "$T/m_stray" "stray widget ID K_STRAY_TEST"

# Mutant 4: choice key >= K_COUNT overflowing setbase.kval[].
clone_settings "$T/m_kval"
sed -i 's/^const K_TEXT_MONO: u64 = .*/const K_TEXT_MONO: u64 = 250/' "$T/m_kval/kernel/user/settings/setids.fi"
expect_red "kval-bounds" "$T/m_kval" "overflow kval"

# Mutant 5: range arithmetic without a declared *_SPAN in setids.fi.
clone_settings "$T/m_span"
sed -i '/^const K_BT_CONN0_SPAN:/d' "$T/m_span/kernel/user/settings/setids.fi"
printf '\nfn _probe(i: u64) -> u64 { return setids.K_BT_CONN0 + i }\n' >> "$T/m_span/kernel/user/setbt.fi"
expect_red "missing-span" "$T/m_span" "K_BT_CONN0_SPAN is not declared"

printf '\nSETIDS GATE: %d ok, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
