#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gles/run.sh -- gate gles: our own OpenGL (lib/gles, lib/egl) on the CPU against the functional tests of dEQP and the
#   conformance suite of Khronos. Every 8th case, EVERY=1 takes all of them. A case may only be missing for a reason in not-offered.txt. Then the same cases on
#   pictures whose highest row comes first, as windows have them, and the programs in tests/. Needs the root of tools/gpuref/zink.sh and weston.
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
mutant upside egl/surfaces.fi 's/w, h, false)/w, h, true)/' & upside=$!
mutant rows glsl/rows.fi 's/if types.is_scalar(ty) { .* }/if types.is_scalar(ty) { return id }/' & rows=$!
mutant layers gles/attach.fi 's/slice: (\*l).slice + /slice: /' & layers=$!
mutant loops gles/primitive.fi 's/{ return LINE_STRIP }/{ return 0 }/' & loops=$!
mutant offsets gles/fixed.fi 's/(\*r).units \* UNIT/0.0f/' & offsets=$!
mutant forms gles/fixed.fi 's/= forms_of(c)/= setup.forms_none()/' & forms=$!
mutant stale gles/program.fi 's/if (\*p).is_linked { return p }/if true { return p }/' & stale=$!
wait "$ours" && ck "the library builds" ok || { ck "the library builds" no; grep '^error' -A3 "$D/ours/libEGL.so.1.log" | head; exit 1; }
wait "$upside" && ck "the library with pictures from the top builds" ok || ck "the library with pictures from the top builds" no
wait "$rows" && ck "counter-proof: mutant rows builds" ok || ck "counter-proof: mutant rows builds" no
wait "$layers" && ck "counter-proof: mutant layers builds" ok || ck "counter-proof: mutant layers builds" no
wait "$loops" && ck "counter-proof: mutant loops builds" ok || ck "counter-proof: mutant loops builds" no
wait "$offsets" && ck "counter-proof: mutant offsets builds" ok || ck "counter-proof: mutant offsets builds" no
wait "$forms" && ck "counter-proof: mutant forms builds" ok || ck "counter-proof: mutant forms builds" no
wait "$stale" && ck "counter-proof: mutant stale builds" ok || ck "counter-proof: mutant stale builds" no

cat tools/gles/functional.txt tools/gles/khronos.txt > "$D/groups"
conformance() { # <name> <library>
    if cases "$2" "$D/results" --groups "$D/groups" --every "$EVERY" > "$D/totals"; then ck "$(wc -l < "$D/results") conformance cases, $1" ok
    else ck "conformance cases, $1" no; grep '^WRONG' "$D/totals" | head -n 20 | cut -c1-220; fi
    grep '^ALL' "$D/totals"
}
conformance "lowest row first" "$D/ours/libEGL.so.1"
conformance "highest row first" "$D/upside/out/libEGL.so.1"
# windows keep blue first and the highest row, so these copies take other ways than between pictures of the application; the sample may miss them
printf '%s\n' "gles3 dEQP-GLES3.functional.fbo.invalidate.*.unbind_blit_msaa_*" "khr-gl33 KHR-GL33.framebuffer_blit.*" > "$D/group"
cases "$D/upside/out/libEGL.so.1" "$D/results" --groups "$D/group" > "$D/totals" && ck "copies into a window" ok || { ck "copies into a window" no; grep '^WRONG' "$D/totals" | cut -c1-220; }

program() { gcc -O1 -o "$D/$1" "tools/gles/tests/$1.c" -L"$2" -l:libEGL.so.1 -Wl,--allow-shlib-undefined && LD_LIBRARY_PATH="$2" OSUM_VULKAN=cpu timeout 60 "$D/$1"; } # <name> <folder>
passes() { # <name> <command ...>
    if "${@:2}" > "$D/program.log" 2>&1; then ck "$1" ok; else ck "$1" no; grep -v '^ok' "$D/program.log" | head -n 20; fi
}
notices() { if "${@:2}" > "$D/program.log" 2>&1; then ck "counter-proof: mutant $1 is noticed" no; else ck "counter-proof: mutant $1 is noticed" ok; fi; } # <mutant> <command ...>
passes "images of EGL" program images "$D/ours"
passes "what only OpenGL without ES has" program opengl "$D/ours"
passes "windows of EGL" bash tools/gles/windows.sh "$D/ours"
notices layers program images "$D/layers/out"
notices forms program opengl "$D/forms/out"
notices rows bash tools/gles/windows.sh "$D/rows/out"
for m in "loops:gles3 dEQP-GLES3.functional.draw.draw_arrays.line_loop.*" "offsets:gles3 dEQP-GLES3.functional.polygon_offset.*" "stale:khr-gles31 KHR-GLES31.core.program_interface_query.link-failure"; do
    echo "${m#*:}" > "$D/group"
    cases "$D/ours/libEGL.so.1" "$D/results" --groups "$D/group" > /dev/null && ! cases "$D/${m%%:*}/out/libEGL.so.1" "$D/results" --groups "$D/group" > /dev/null \
        && ck "counter-proof: mutant ${m%%:*} is noticed" ok || ck "counter-proof: mutant ${m%%:*} is noticed" no
done
echo "GLES: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
