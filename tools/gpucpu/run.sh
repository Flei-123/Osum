#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpucpu/run.sh -- gate gpucpu: lib/gpu/cpu on the host (fill rule, clipping, edges of the picture, machine code = evaluator),
#   then mutants of the library, each of which must turn the test red. Mutants run side by side.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
rc=0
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
    mutant edgecopy surface.fi 's/if (\*w).copied\[k\] { transfer(w, t, \&(\*p).plane\[k\], k, true) }//' &
    mutant lastpixel link.fi 's/op.OP_ILE, (\*k).along, prog.ldin(p, op.T_I, words.IN_LAST/op.OP_ILT, (*k).along, prog.ldin(p, op.T_I, words.IN_LAST/' &
    mutant scissor raster.fi 's/x1: (\*r).rect.x1/x1: 100000/' &
    wait
} > "$T/mutants"
sort "$T/mutants"
grep -q FAIL "$T/mutants" && rc=1
exit $rc
