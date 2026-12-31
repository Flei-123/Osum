#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gles/run.sh -- gate gles: our own OpenGL ES (lib/gles, lib/egl) on the CPU against the functional conformance tests of Khronos.
#   Every 8th case, EVERY=1 takes all 62000 (10 minutes). A case may only be missing for a reason in not-offered.txt. Needs the root of tools/gpuref/zink.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
EVERY=${EVERY:-8}
JOBS=${JOBS:-16}
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ck() { if [ "$2" = ok ]; then pass=$((pass+1)); echo "  ok   $1"; else fail=$((fail+1)); echo "  FAIL $1"; fi; }
build() { FIRNLIB="$1" "$FIRNC" --shared --opt-level=release-fast -o "$2" "$1/gles/libgles.fi" > "$2.log" 2>&1; } # <lib> <library>
cases() { python3 -I tools/gpuref/gles.py "$@" --jobs "$JOBS" --strict tools/gles/not-offered.txt; }

mutant() { # <name> <file below lib> <sed expression>
    mkdir -p "$D/$1"; cp -r lib "$D/$1/lib"
    sed -i "$3" "$D/$1/lib/$2"
    cmp -s "lib/$2" "$D/$1/lib/$2" && return 1
    mkdir "$D/$1/out"; build "$D/$1/lib" "$D/$1/out/libEGL.so.1"
}

generated() { # the numbers and the exported functions come from the headers of Khronos
    local d="$D/generated"
    mkdir -p "$d/lib" "$d/tools"; cp -r lib/gles lib/egl "$d/lib/"; cp -r tools/gles "$d/tools/"
    python3 tools/gles/genenums.py "$d" > /dev/null && python3 tools/gles/gencalls.py "$d" > /dev/null && diff -r lib/gles "$d/lib/gles" && diff -r lib/egl "$d/lib/egl"
}

generated > "$D/generated.log" 2>&1 && ck "generated files are up to date" ok || { ck "generated files are up to date" no; head -n 5 "$D/generated.log"; }
mkdir "$D/ours"
build "$PWD/lib" "$D/ours/libEGL.so.1" & ours=$!
mutant loops gles/fixed.fi 's/{ return LINE_STRIP }/{ return POINTS }/' & loops=$!
mutant offsets gles/fixed.fi 's/(\*r).units \* UNIT/0.0f/' & offsets=$!
wait "$ours" && ck "the library builds" ok || { ck "the library builds" no; grep '^error' -A3 "$D/ours/libEGL.so.1.log" | head; exit 1; }
wait "$loops" && ck "counter-proof: mutant loops builds" ok || ck "counter-proof: mutant loops builds" no
wait "$offsets" && ck "counter-proof: mutant offsets builds" ok || ck "counter-proof: mutant offsets builds" no

if cases "$D/ours/libEGL.so.1" "$D/results" --groups tools/gles/functional.txt --every "$EVERY" > "$D/totals"; then ck "$(wc -l < "$D/results") conformance cases" ok
else ck "conformance cases" no; grep '^WRONG' "$D/totals" | head -n 20 | cut -c1-220; fi
grep '^ALL' "$D/totals"
for m in loops:draw.draw_arrays.line_loop offsets:polygon_offset; do
    echo "gles3 dEQP-GLES3.functional.${m#*:}.*" > "$D/group"
    cases "$D/ours/libEGL.so.1" "$D/results" --groups "$D/group" > /dev/null && ! cases "$D/${m%%:*}/out/libEGL.so.1" "$D/results" --groups "$D/group" > /dev/null \
        && ck "counter-proof: mutant ${m%%:*} is noticed" ok || ck "counter-proof: mutant ${m%%:*} is noticed" no
done
echo "GLES: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
