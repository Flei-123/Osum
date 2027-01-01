#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpueu/jobs.sh <directory> -- whole jobs for both generations, written without hardware (built as <directory>/device and
#   <directory>/triangles and /between), must be explained by Mesa's decoder without an unknown command, and every draw must be in there.
set -uo pipefail
cd "$(dirname "$0")/../.."
T=$1
rc=0
for chip in 22806 39497; do # 5916, 9A49
    "$T/triangles" trace $chip "$T/draws.$chip" 1 && "$T/device" trace $chip "$T/computes.$chip" 1 && "$T/between" $chip "$T/between.$chip" || { echo "FAIL  no job for chip $chip"; exit 1; }
done
bash tools/gpuref/decode.sh "$T"/draws.22806 "$T"/draws.39497 "$T"/computes.22806 "$T"/computes.39497 "$T"/between.22806 "$T"/between.39497 || exit 1
check() { # <file> <command> <how often>
    local n; n=$(grep -c "^0x[0-9a-f]*:  0x[0-9a-f]*:  $2 *$" "$1.txt")
    if grep -q 'unknown instruction' "$1.txt"; then echo "FAIL  $(basename "$1"): unknown command"; rc=1
    elif [ "$n" -ne "$3" ]; then echo "FAIL  $(basename "$1"): $n times $2, not $3"; rc=1
    else echo "OK    $(basename "$1"): $n times $2"; fi
}
for chip in 22806 39497; do check "$T/draws.$chip" 3DPRIMITIVE 41; check "$T/computes.$chip" GPGPU_WALKER 16; done
says() { # <file> <command> <line>...: the last one of these commands has these fields
    local name text field; name="$(basename "$1") $2"
    text=$(tac "$1.txt" | sed "/:  $2 *\$/q" | tac | awk 'NR > 1 && /^0x[0-9a-f]*:  0x[0-9a-f]*:  /{ exit } { print }')
    shift 2
    for field in "$@"; do
        case "$text" in *"    $field"*) ;; *) echo "FAIL  $name: not \"$field\""; rc=1; return ;; esac
    done
    echo "OK    $name"
}
for chip in 22806 39497; do
    f="$T/between.$chip"
    check "$f" 3DPRIMITIVE 1
    says "$f" 3DSTATE_VF_TOPOLOGY "Primitive Topology Type: 34 (PATCHLIST_3)"
    says "$f" 3DSTATE_TE "TE Enable: true" "TE Domain: 0 (QUAD)" "Partitioning: 1 (ODD_FRACTIONAL)" "Output Topology: 2 (TRI_CW)"
    says "$f" 3DSTATE_DS "Enable: true" "Dispatch Mode: 1 (SIMD8_SINGLE_PATCH)"
    says "$f" 3DSTATE_GS "Enable: true" "Expected Vertex Count: 3" "Output Topology: 5 (TRISTRIP)" "Dispatch Mode: 3 (SIMD8)" "Instance Control: 1"
    says "$f" 3DSTATE_CLIP "Force Zero RTA Index Enable: false"
done
# Gen9 runs the four vertices of the patch in one thread, Gen12 one vertex of eight patches
says "$T/between.22806" 3DSTATE_HS "Enable: true" "Instance Count: 0" "Dispatch Mode: 0 (SINGLE_PATCH)"
says "$T/between.39497" 3DSTATE_HS "Enable: true" "Instance Count: 3" "Dispatch Mode: 2 (8_PATCH)"
says "$T/between.39497" 3DSTATE_TE "Patch Header Layout: 2 (REVERSED)"
exit $rc
