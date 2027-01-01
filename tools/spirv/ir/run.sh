#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/spirv/ir/run.sh -- gate spirvir: lib/spirv/ir translates self-checking shaders and random programs, gpu.ir runs them.
#   Afterwards mutants of the translator, each of which must turn at least one shader red.
#   needs glslangValidator and spirv-as.
set -uo pipefail
cd "$(dirname "$0")/../../.."
. tools/lib/firnenv.sh
RANDOM_SHADERS=${RANDOM_SHADERS:-150}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
rc=0
build() { FIRNLIB="$1" "$FIRNC" --profile=app tools/spirv/ir/run.fi -o "$2" > "$2.log" 2>&1; }
build "$PWD/lib" "$T/run" || { echo "FAIL  build"; grep -v '^warning' "$T/run.log" | head -20; exit 1; }
mkdir "$T/random"
python3 tools/spirv/ir/random_shaders.py "$T/random" "$RANDOM_SHADERS" 1 || exit 1
for s in tools/spirv/ir/shaders/*.frag "$T"/random/*.frag; do
    b=$(basename "$s" .frag)
    glslangValidator -V "$s" -o "$T/$b.spv" > "$T/$b.log" 2>&1 || { echo "FAIL  glslang $b"; head -5 "$T/$b.log"; rc=1; }
done
for s in tools/spirv/ir/shaders/*.spvasm; do
    b=$(basename "$s" .spvasm)
    spirv-as --target-env spv1.3 "$s" -o "$T/$b.spv" && spirv-val "$T/$b.spv" || { echo "FAIL  spirv-as $b"; rc=1; }
done
timeout 60 "$T/run" "$T"/*.spv || { echo "FAIL  shaders"; rc=1; }
mutant() { # <name> <file> <sed expression>
    local d="$T/$1"
    mkdir -p "$d"; cp -r lib "$d/lib"
    sed -i "$3" "$d/lib/spirv/ir/$2"
    if cmp -s "lib/spirv/ir/$2" "$d/lib/spirv/ir/$2"; then echo "FAIL  mutant $1 changed nothing"; rc=1; rm -rf "$d"; return; fi
    if ! build "$d/lib" "$d/run"; then echo "FAIL  mutant $1 does not build"; rc=1
    elif timeout 60 "$d/run" "$T"/*.spv > /dev/null 2>&1; then echo "FAIL  mutant $1 not noticed"; rc=1
    else echo "OK    mutant $1 is red"; fi
    rm -rf "$d"
}
mutant uses uses.fi 's/if home != 0 && home != cur/if home == 0xFFFFFFFF/'
mutant leak nest.fi 's/if ((done.leak_cont .*$//'
mutant rowmajor types.fi 's/if l.row_major { l.step = l.matrix_stride }//'
mutant fallthrough flow.fi 's/if target != otherwise && !switch.seen_before(m, p, k)/if target != otherwise/'
mutant dynamic dynamic.fi 's/if mark(f, arg) { changed = true }//'
mutant specialized specialize.fi 's/if o == 135 { return op.OP_SDIV }/if o == 135 { return op.OP_UDIV }/'
mutant carry wide.fi 's/OP_IADD, a, b), a)) }/OP_IADD, a, b), prog.iconst(p, 0))) }/'
mutant signed_high wide.fi 's/unsigned, if_negative(p, a, b)/unsigned, if_negative(p, b, b)/'
mutant condition uses.fi 's/var k: usize = 1 /var k: usize = 2 /'
mutant length length.fi 's/OP_UMAX, bytes, first), first)/OP_UMAX, bytes, first), prog.iconst(p, 0))/'
mutant same_label flow.fi 's/if yes.to == no.to { follow(f, yes, merge) }/if yes.to == no.to { go(f, yes, merge) }/'
mutant past_end pointer.fi 's/    return n - 1$/    return i/'
mutant half ../../gpu/pixel/pack.fi 's/prog.iconst(p, 0xFFF)/prog.iconst(p, 0x1000)/'
exit $rc
