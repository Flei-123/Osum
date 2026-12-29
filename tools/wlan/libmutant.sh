#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/libmutant.sh -- host tests of lib/wlan and their counter-proofs (source it).
#   lib_judge    builds a harness, runs it and adds the results of its judge to pass/fail
#   lib_mutants  the test must fail with every single change of a table on stdin, one change per line:
#                <sed expression>@<what the change breaks>@<file below lib/wlan>
# Needs from the caller: $FIRNC, a scratch directory $D, pass, fail, ok() and bad().

LIB_MUTANT_JOBS=8

lib_judge() { # <harness.fi> <judge.py, or - when the harness judges itself>; ends the test when the harness does not build
    local name harness out
    name=$(basename "$1" .fi); harness="$D/$name"; out="$D/$name.out"
    if ! $FIRNC "$1" -o "$harness" 2> "$D/$name.err"; then
        bad "$1 builds"; head -20 "$D/$name.err"; echo "RESULT pass=$pass fail=$fail"; exit 1
    fi
    ok "$1 builds"
    if [ "$2" = - ]; then
        if "$harness"; then ok "$1 passes"; else bad "$1 (rc=$?)"; fi
        return
    fi
    if ! python3 -I "$2" "$harness" > "$out" && ! grep -q '^  FAIL' "$out"; then bad "$2 ends without a verdict"; fi
    grep -v '^  OK' "$out"
    pass=$((pass + $(grep -c '^  OK' "$out"))); fail=$((fail + $(grep -c '^  FAIL' "$out")))
}

lib_mutant() { # <copy of lib/> <harness.fi> <judge.py or -> <sed expression> <description> <module>
    mkdir -p "$1"; cp -r lib/. "$1/"
    sed -i "$4" "$1/wlan/$6"
    if cmp -s "lib/wlan/$6" "$1/wlan/$6"; then echo "BAD mutant did not change the source: $5"; return; fi
    if ! FIRNLIB="$1" $FIRNC "$2" -o "$1/harness" 2> /dev/null; then echo "BAD mutant does not build: $5"; return; fi
    local run=("$1/harness")
    [ "$3" = - ] || run=(python3 -I "$3" "$1/harness")
    if "${run[@]}" > /dev/null 2>&1; then echo "BAD mutant NOT caught: $5"; else echo "GOOD mutant caught: $5"; fi
    rm -rf "$1"
}

lib_mutants() { # <harness.fi> <judge.py, or - when the harness judges itself>
    local n=0 k expr what module verdict text dir
    dir=$(mktemp -d "$D/mutants.XXXXXX")
    while IFS='@' read -r expr what module; do
        [ -n "$expr" ] || continue
        while [ "$(jobs -rp | wc -l)" -ge "$LIB_MUTANT_JOBS" ]; do wait -n; done
        n=$((n+1))
        lib_mutant "$dir/lib$n" "$1" "$2" "$expr" "$what" "$module" > "$dir/verdict$n" &
    done
    wait
    for ((k = 1; k <= n; k++)); do
        read -r verdict text < "$dir/verdict$k"
        if [ "$verdict" = GOOD ]; then ok "$text"; else bad "${text:-mutant $k gave no verdict}"; fi
    done
}
