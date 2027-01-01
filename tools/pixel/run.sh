#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/pixel/run.sh -- gate pixel: formats, places of mip levels and slices, surface states and depth buffers of random images must be
#   word for word what Mesa's isl makes of them, for Gen9 and Gen12, and random blocks of every compressed format must have the pixels Mesa
#   finds in them. Then mutants. Without the reference the gate is skipped (77).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
reference() { # <C file> <directory>
    mkdir "$2"
    bash tools/gpuref/tool.sh "$1" "$2" > "$2.log" 2>&1
    case $? in
        0) ;;
        77) echo "SKIP  no reference, see tools/gpuref/build.sh"; return 77 ;;
        *) echo "FAIL  build $1"; tail -20 "$2.log"; return 1 ;;
    esac
}
reference tools/pixel/reference.c "$T/layouts" & A=$!
reference tools/pixel/blocks.c "$T/blocks" || { rc=$?; wait; exit $rc; }
wait $A || exit $?
compare() { # layouts|blocks <directory of lib> <working directory>
    FIRNLIB="$2" "$FIRNC" --profile=app "tools/pixel/$1.fi" -o "$3/$1" > "$3/log" 2>&1 || { echo "FAIL  build $1"; grep -A4 '^error' "$3/log" | head -20; return 2; }
    [ "$3" = "$T/$1" ] || cp "$T/$1/tool" "$3/tool"
    "$3/$1" "$3/records" || { echo "FAIL  $1"; return 1; }
    tools/gpuref/inside.sh "$3" /work/tool /work/records
}
compare layouts "$PWD/lib" "$T/layouts" || exit 1
compare blocks "$PWD/lib" "$T/blocks" || exit 1
mutant() { # <name> <file below lib> <sed expression> [blocks]
    local d="$T/$1"
    mkdir -p "$d"; cp -r lib "$d/lib"
    sed -i "$3" "$d/lib/$2"
    if cmp -s "lib/$2" "$d/lib/$2"; then echo "FAIL  mutant $1 changed nothing"; return; fi
    compare "${4:-layouts}" "$d/lib" "$d" > "$d/out" 2>&1
    case $? in
        0) echo "FAIL  mutant $1 not noticed" ;;
        2) echo "FAIL  mutant $1 does not build" ;;
        *) echo "OK    mutant $1 is red" ;;
    esac
}
{
    mutant half gpu/pixel/format.fi 's/\[128, 129, 148/[129, 128, 148/' &
    mutant blend4 vulkan/vkformats.fi 's/ \&\& (\*f).bits\[0\] != FOUR_BITS//' &
    mutant tenbits gpu/pixel/format.fi 's/^    if (\*f).bits\[0\] == 10 .*$//' &
    mutant level gpu/gfx/surface.fi 's/((\*i).level << 4) | ((\*i).levels - 1)/((*i).level << 4) | (*i).levels/' &
    mutant array gpu/gfx/surface.fi 's/ || (\*c).gen != chip.GEN12)/)/' &
    mutant cube gpu/gfx/surface.fi 's/return (\*i).slices \/ 6/return (*i).slices/' &
    mutant distance gpu/gfx/surface.fi 's/(\*i).slice_rows \/ 4/(*i).slice_rows/' &
    mutant volumestep gpu/pixel/sheet.fi 's/^const VOLUME_STEP: u32 = 32/const VOLUME_STEP: u32 = 4/' &
    mutant notesize gpu/gfx/side.fi 's/down: 512/down: 1024/' &
    mutant notevalue gpu/gfx/surface.fi 's/(\*r).map + 48/(*r).map + 52/' &
    mutant noteddepth gpu/gfx/draw/tests.fi 's/rt.st32(c, 1, (\*x).value\[0\])/rt.st32(c, 1, 0)/' &
    mutant depthlevel gpu/gfx/draw/tests.fi 's/extent | ((\*i).level << 16)/extent/' &
    mutant depthslices gpu/gfx/draw/tests.fi 's/let most: u32 = (\*i).slices - 1/let most: u32 = (*i).slice + (*i).slices - 1/' &
    mutant samplebits gpu/gfx/surface.fi 's/^const FOUR_SAMPLES: u32 = 2 << 3/const FOUR_SAMPLES: u32 = 3 << 3/' &
    mutant samplenotes gpu/gfx/side.fi 's/down: 32, step: 4/down: 64, step: 4/' &
    mutant weaving gpu/pixel/weave.fi 's/(pixels + 1) \/ 2 \* 4/pixels * 2/' &
    mutant astcnumber gpu/pixel/format.fi 's/ 512 + 64/ 513 + 64/' blocks &
    mutant astcsize gpu/pixel/format.fi 's/\[4, 4, 5, 5, 6, 5/[4, 4, 5, 5, 6, 6/' blocks &
    mutant threes gpu/pixel/unpack/sequence.fi 's/if c \& 3 == 3 {/if c \& 3 == 2 {/' blocks &
    mutant fives gpu/pixel/unpack/sequence.fi 's/if c \& 7 == 5 {/if c \& 7 == 6 {/' blocks &
    mutant parts gpu/pixel/unpack/astc.fi 's/if parts == 3 { even = 6 }//' blocks &
    mutant plane gpu/pixel/unpack/astc.fi 's/if (\*g).planes == 2 { each.*$//' blocks &
    mutant middle gpu/pixel/unpack/lines.fi 's/(c\[0\] + c\[2\]) >> 1/c[0]/' blocks &
    mutant sign6 gpu/pixel/unpack/bc6.fi 's/return -whole_signed(-x, n)/return x/' blocks &
    mutant anchor gpu/pixel/unpack/subsets.fi 's/ || THIRD_OF_THREE\[shape as usize\] as u32 == pixel//' blocks &
    mutant rotation gpu/pixel/unpack/bc7.fi 's/if rotation != 0 {/if false {/' blocks &
    mutant holes gpu/pixel/unpack/bc.fi 's/ \&\& first <= second//' blocks &
    mutant fewsteps gpu/pixel/unpack/bc.fi 's/if a <= b { steps = FEW_STEPS }//' blocks &
    wait
} > "$T/mutants"
sort "$T/mutants"
! grep -q FAIL "$T/mutants"
