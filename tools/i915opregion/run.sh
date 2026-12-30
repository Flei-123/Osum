#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/i915opregion/run.sh -- which firmware ranges a graphics driver may copy (lib/gpu/intel/opregion.fi), host oracle with
# negative controls. The kernel export is compiled by every kernel build; what i915 does with the copy: gate lkpii915load.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/summary.sh; summary_begin I915OPREGION
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
LIB_FILE=lib/gpu/intel/opregion.fi

if FIRNLIB="$PWD/lib" "$FIRNC" --profile=app tools/i915opregion/oracle.fi -o "$D/oracle" > "$D/c.txt" 2>&1; then
    "$D/oracle" > "$D/o.txt" 2>&1; rc=$?
    sed -n 's/^FAIL /  FAIL  /p' "$D/o.txt"
    [ "$rc" = 0 ] && ok "oracle: $(grep -c '^OK ' "$D/o.txt") promises" || bad "oracle rc=$rc"
else
    bad "oracle build"; head -5 "$D/c.txt"
fi

# mutate <name> <sed>: the oracle against a lib with one rule broken must go red.
mutate() {
    local m="$D/mut-$1"
    mkdir -p "$m/gpu/intel"
    sed "$2" "$LIB_FILE" > "$m/gpu/intel/opregion.fi"
    if cmp -s "$LIB_FILE" "$m/gpu/intel/opregion.fi"; then bad "control $1: the sed changed nothing"; return; fi
    FIRNLIB="$m" "$FIRNC" --profile=app tools/i915opregion/oracle.fi -o "$m/oracle" > "$m/c.txt" 2>&1 || { bad "control $1: build"; return; }
    "$m/oracle" > "$m/o.txt" 2>&1 && bad "control $1: oracle stays green" || ok "control $1: oracle goes red"
}
mutate nosignature 's/|| !has_signature(hdr) {/{/'
mutate loosesize   's/phys == asls \&\& size <= BASE_SIZE/phys == asls/'
mutate anyinside   's/phys == asls \&\& size <= BASE_SIZE/phys >= asls \&\& size <= BASE_SIZE/'
mutate absolute    's/if major > 2 || byte_at(hdr, OFF_MINOR) >= 1 {/if false {/'
mutate nocap       's/ || rvds > VBT_MAX//'
mutate swsci       's/(low \& ~MBOX_SWSCI)/(low)/'

summary_emit "$pass" "$fail" 7
