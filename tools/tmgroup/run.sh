#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Host gate for the task manager row view (kernel/user/tmview.fi): collapsed by default, family row = one selectable row
# with a fold arrow, indented children, fold state kept. Mutants must turn the oracle red.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

make_lib() { # <dir> <tmview source>
    local dir=$1 src=$2 d
    mkdir -p "$dir"
    for d in lib/*; do
        ln -s "$ROOT/$d" "$dir/$(basename "$d")"
    done
    cp "$src" "$dir/tmview.fi"
}

run_model() { # <name>
    local name=$1 rc nbad nok
    FIRNLIB="$T/$name-lib" "$FIRNC" tools/tmgroup/model.fi -o "$T/$name" 2> "$T/$name.err" || { head -5 "$T/$name.err"; return 2; }
    "$T/$name" > "$T/$name.txt" 2>&1
    rc=$?
    nbad=$(grep -c '^FAIL' "$T/$name.txt")
    nok=$(grep -c '^OK' "$T/$name.txt")
    [ "$rc" = 0 ] && [ "$nbad" = 0 ] && [ "$nok" -ge 10 ] && return 0
    sed -n 's/^FAIL /  FAIL  oracle: /p' "$T/$name.txt"
    return 1
}

make_lib "$T/real-lib" kernel/user/tmview.fi
if run_model real; then
    n=$(grep -c '^OK' "$T/real.txt")
    ok "oracle: $n promises OK, no FAIL"
    pass=$((pass+n-1))
else
    bad "oracle is red on the real tmview"
fi

mutate() { # <name> <sed expression>
    local name=$1 expr=$2
    cp kernel/user/tmview.fi "$T/$name.fi"
    sed -i "$expr" "$T/$name.fi"
    if cmp -s kernel/user/tmview.fi "$T/$name.fi"; then
        bad "mutant $name does not change tmview"
        return
    fi
    make_lib "$T/$name-lib" "$T/$name.fi"
    if run_model "$name" > /dev/null 2>&1; then
        bad "mutant $name survives (oracle stays green)"
    else
        ok "mutant $name is caught"
    fi
}
mutate open_default 's/^    if f < MAXS {$/    if f < MAXS {\n        fam_open[(f) as usize] = 1 as u8\n        return/'
mutate family_is_head 's/emit(FAM_BASE + f, 0, LVL_ROW | LVL_CLOSED)/emit(FAM_BASE + f, 1, LVL_ROW | LVL_CLOSED)/'
mutate flat_children 's/emit(in_slot\[(j) as usize\], 0, LVL_CHILD)/emit(in_slot[(j) as usize], 0, LVL_ROW)/'
mutate no_arrow 's/LVL_ROW | LVL_OPEN)/LVL_ROW)/'

printf 'tmgroup: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
