#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpucpu/run.sh -- gate gpucpu: lib/gpu/cpu on the host (fill rule, clipping, edges of the picture, machine code = evaluator,
#   one thread = many threads, programs for covered blocks = the one for all), then mutants of the library, each of which must turn the test red. Mutants run side by side.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
rc=0
export OSUM_VULKAN_THREADS=8
build() { FIRNLIB="$1" "$FIRNC" --profile=app tools/gpucpu/test.fi -o "$2" > "$2.log" 2>&1; }
build "$PWD/lib" "$T/test" || { echo "FAIL  build"; grep -v '^warning' "$T/test.log" | head -20; exit 1; }
timeout 60 "$T/test" || rc=1
mutant() { # <name> <file below lib/gpu/cpu> <sed expression>
    local d="$T/$1"
    mkdir -p "$d/lib"; cp -r lib/gpu "$d/lib/gpu"
    sed -i "$3" "$d/lib/gpu/cpu/$2"
    if cmp -s "lib/gpu/cpu/$2" "$d/lib/gpu/cpu/$2"; then echo "FAIL  mutant $1 changed nothing"
    elif ! build "$d/lib" "$d/test"; then echo "FAIL  mutant $1 does not build"
    elif timeout 60 "$d/test" > /dev/null 2>&1; then echo "FAIL  mutant $1 not noticed"
    else echo "OK    mutant $1 is red"; fi
}
{
    mutant fillrule setup.fi 's/== 0 \&\& (\*r).t\[k\] > 0) { return 1 }/== 0 \&\& (*r).t[k] > 0) { return 0 }/' &
    mutant nearplane clip.fi 's/if plane == 0 { return (\*v).z }/if plane == 0 { return 1.0 }/' &
    mutant farplane clip.fi 's/if plane == 1 { return (\*v).w - (\*v).z }/if plane == 1 { return 1.0 }/' &
    mutant eyeplane clip.fi 's/^const PLANES: u32 = 7/const PLANES: u32 = 0/' &
    mutant edgecopy surface.fi 's/transfer(w, t, &(\*p).plane\[k\], k, true)//' &
    mutant lastpixel link.fi 's/op.OP_ILT, (\*k).along, limit(k, 1)/op.OP_ILE, (*k).along, limit(k, 1)/' &
    mutant scissor setup.fi 's/smaller((\*limit).x1, /smaller(100000, /' &
    mutant fillrows fill.fi 's/while y <= r.y1 {/while y < r.y1 {/' &
    wait
    mutant tilelist bins.fi 's/ <= 0 { return false }/ <= 4000000 { return false }/' &
    mutant order scene.fi 's/lists: u64 = (\*batch(s, k)).lists/lists: u64 = (*batch(s, (*s).n - 1 - k)).lists/' &
    mutant notwhole paint.fi 's/if (\*t).s\[k\] < 0 { x = (\*clip).x1 }//' &
    mutant alleven paint.fi 's/^    return 0$/    return 1/' &
    mutant solidedge paint.fi 's/let to: i64 = (x.whole.hi + 1) /let to: i64 = (x.whole.hi + 4) /' &
    mutant oneseat team.fi 's/(\*j).ctx, first as usize, item/(*j).ctx, 0, item/' &
    mutant nothreads team.fi 's/if kind == jobs.WORKER_KIND .*$//' &
    wait
} > "$T/mutants"
sort "$T/mutants"
grep -q FAIL "$T/mutants" && rc=1
exit $rc
