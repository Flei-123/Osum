#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/pixel/run.sh -- gate pixel: formats, places of mip levels and slices, surface states and depth buffers of random images must be
#   word for word what Mesa's isl makes of them, for Gen9 and Gen12. Then mutants. Without the reference the gate is skipped (77).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir "$T/isl"
bash tools/gpuref/tool.sh tools/pixel/reference.c "$T/isl" > "$T/isl.log" 2>&1
case $? in
    0) ;;
    77) echo "SKIP  no reference, see tools/gpuref/build.sh"; exit 77 ;;
    *) echo "FAIL  build reference.c"; tail -20 "$T/isl.log"; exit 1 ;;
esac
compare() { # <directory of lib> <working directory>
    FIRNLIB="$1" "$FIRNC" --profile=app tools/pixel/layouts.fi -o "$2/layouts" > "$2/log" 2>&1 || { echo "FAIL  build layouts"; grep -A4 '^error' "$2/log" | head -20; return 2; }
    [ "$2" = "$T/isl" ] || cp "$T/isl/tool" "$2/tool"
    "$2/layouts" "$2/records" || { echo "FAIL  layouts"; return 1; }
    tools/gpuref/inside.sh "$2" /work/tool /work/records
}
compare "$PWD/lib" "$T/isl" || exit 1
mutant() { # <name> <file below lib> <sed expression>
    local d="$T/$1"
    mkdir -p "$d"; cp -r lib "$d/lib"
    sed -i "$3" "$d/lib/$2"
    if cmp -s "lib/$2" "$d/lib/$2"; then echo "FAIL  mutant $1 changed nothing"; return; fi
    compare "$d/lib" "$d" > "$d/out" 2>&1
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
    mutant depthlevel gpu/gfx/draw/tests.fi 's/rt.st32(c, 7, (\*i).level << 16)/rt.st32(c, 7, 0)/' &
    mutant samplebits gpu/gfx/surface.fi 's/^const FOUR_SAMPLES: u32 = 2 << 3/const FOUR_SAMPLES: u32 = 3 << 3/' &
    mutant samplenotes gpu/gfx/side.fi 's/down: 32, step: 4/down: 64, step: 4/' &
    mutant weaving gpu/pixel/weave.fi 's/(pixels + 1) \/ 2 \* 4/pixels * 2/' &
    wait
} > "$T/mutants"
sort "$T/mutants"
! grep -q FAIL "$T/mutants"
