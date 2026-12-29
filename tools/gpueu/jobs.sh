#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpueu/jobs.sh <directory> -- whole jobs for both generations, written without hardware (built as <directory>/device and
#   <directory>/triangles), must be explained by Mesa's decoder without an unknown command, and every draw must be in there.
set -uo pipefail
cd "$(dirname "$0")/../.."
T=$1
rc=0
for chip in 22806 39497; do # 5916, 9A49
    "$T/triangles" trace $chip "$T/draws.$chip" 1 && "$T/device" trace $chip "$T/computes.$chip" 1 || { echo "FAIL  no job for chip $chip"; exit 1; }
done
bash tools/gpuref/decode.sh "$T"/draws.22806 "$T"/draws.39497 "$T"/computes.22806 "$T"/computes.39497 || exit 1
check() { # <file> <command> <how often>
    local n; n=$(grep -c "^0x[0-9a-f]*:  0x[0-9a-f]*:  $2 *$" "$1.txt")
    if grep -q '^unknown instruction' "$1.txt"; then echo "FAIL  $(basename "$1"): unknown command"; rc=1
    elif [ "$n" -ne "$3" ]; then echo "FAIL  $(basename "$1"): $n times $2, not $3"; rc=1
    else echo "OK    $(basename "$1"): $n times $2"; fi
}
for chip in 22806 39497; do check "$T/draws.$chip" 3DPRIMITIVE 40; check "$T/computes.$chip" GPGPU_WALKER 16; done
exit $rc
