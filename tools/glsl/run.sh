#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/glsl/run.sh -- gate glsl: lib/glsl turns shaders of OpenGL ES 2 to 3.2 into SPIR-V that spirv-val and Nunatak's own way to the
#   GPU take, and refuses each shader in refused/. In exact_* `invariant` must arrive. Then mutants of the translator, each of which must turn the test red.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
rc=0

build() { FIRNLIB="$1" "$FIRNC" --profile=app tools/glsl/run.fi -o "$2" > "$2.log" 2>&1; } # <lib> <program>

# Vulkan wants the format of an image in its type; lib/spirv/imageformat.fi says why it stands elsewhere here.
rules_for() { case $1 in images.*) echo spv1.0;; *) echo vulkan1.0;; esac; } # <shader>

judge() { # <program> <folder>: every shader by itself
    local s bad=0
    mkdir -p "$2"; cp tools/glsl/shaders/* tools/glsl/refused/* "$2/"
    for s in tools/glsl/shaders/*; do
        s=$(basename "$s")
        if ! timeout 20 "$1" "$2/$s" > "$2/log" 2>&1; then echo "FAIL  $s: $(head -1 "$2/log")"; bad=1; continue; fi
        if [[ $s != own_* ]] && command -v spirv-val >/dev/null 2>&1 && ! spirv-val --target-env "$(rules_for "$s")" "$2/$s.spv" > "$2/log" 2>&1; then
            echo "FAIL  $s: $(head -1 "$2/log")"; bad=1; continue
        fi
        if [ "$(timeout 20 "$1" "$2/$s" | grep -c '^exact')" != "$(case $s in exact_*) echo 1;; *) echo 0;; esac)" ]; then
            echo "FAIL  $s: invariant is lost or added"; bad=1; continue
        fi
        echo "OK    $s"
    done
    for s in tools/glsl/refused/*; do
        s=$(basename "$s")
        timeout 20 "$1" "$2/$s" > "$2/log" 2>&1
        if grep -q "ERROR: 0:" "$2/log"; then echo "OK    refused $s"; else echo "FAIL  not refused: $s"; bad=1; fi
    done
    return $bad
}

command -v spirv-val >/dev/null 2>&1 || echo "SKIP  spirv-val not installed, only our own validator judges"
build "$PWD/lib" "$T/run" || { echo "FAIL  build"; grep -v '^warning\|^ld:' "$T/run.log" | head -30; exit 1; }
judge "$T/run" "$T/all" || rc=1

mutant() { # <name> <file below lib/glsl> <sed expression>
    local d="$T/$1"
    mkdir -p "$d"; cp -r lib "$d/lib"
    sed -i "$3" "$d/lib/glsl/$2"
    if cmp -s "lib/glsl/$2" "$d/lib/glsl/$2"; then echo "FAIL  mutant $1 changed nothing"
    elif ! build "$d/lib" "$d/run"; then echo "FAIL  mutant $1 does not build"
    elif judge "$d/run" "$d/all" > /dev/null; then echo "FAIL  mutant $1 not noticed"
    else echo "OK    mutant $1 is red"; fi
    rm -rf "$d"
}
{
    mutant colors assemble.fi 's/is_used(u, "gl_FragColor") \&\& /false \&\& /' &
    mutant order qualifier.fi 's/rank <= last {/false {/' &
    mutant invariant refer.fi 's/unit.INVARIANT != 0/unit.INVARIANT == 99/' &
    mutant blocks packing.fi 's/if rules \& TIGHT != 0 { return x }//' &
    mutant shared atomic.fi 's/!value.is_writable(u, to)/false/' &
    mutant counters counter.fi 's/unit.fail(u, "another counter is there already")//' &
    mutant pictures image.fi 's/access \& types.READ_ONLY != 0/false/' &
    mutant formats refer.fi 's/if p.format != 0 {/if false {/' &
    mutant depth assemble.fi 's/spv.MODE_ORIGINUPPERLEFT/spv.MODE_DEPTHREPLACING/' &
    mutant conversions extensions.fi 's/^const CONVERSIONS: u64 = .*/const CONVERSIONS: u64 = 0xFFFFFFFFFFFFFFFF/' &
    mutant fetching fetch.fi 's/ && unit.has(u, extensions.FETCH) }$/ }/' &
    mutant places interpolate.fi 's/(\*p).class != spv.SC_INPUT || //' &
    wait
} > "$T/mutants"
sort "$T/mutants"
grep -q FAIL "$T/mutants" && rc=1
exit $rc
