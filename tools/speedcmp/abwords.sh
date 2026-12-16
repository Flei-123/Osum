#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/speedcmp/common.sh
. tools/lib/smpwords.sh
KERNEL_A=${1:?kernel A (absolute path)}; WORDS_A=${2-}; KERNEL_B=${3:?kernel B (absolute path)}; WORDS_B=${4-}
OUT=${5:?outdir}; FILTER=${6:?test filter}; RUNS=${7:-5}
mkdir -p "$OUT/a" "$OUT/b"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
build_bench "$ROOT" "$W/speedbench" || exit 1
export SPEED_SMP=${SPEED_SMP:-1} SPEED_RUNS=$RUNS SPEED_ONLY="$FILTER" SPEED_MIN_MS=${SPEED_MIN_MS:-0}
export SPEED_SCRIPT=${SPEED_SCRIPT:-'/bin/speedbench;cat /proc/bench;exit'}
build_osum_disk "$ROOT" "$W/speedbench" "$W" "$W/disk.img" || exit 1

# Keep all vCPUs inside one quiet shared-L3 domain so Linux CFS does not migrate
# busy-spinning vCPUs across NUMA/CCX boundaries, and interleave A/B/B/A serially
# so the two variants never compete with each other and share any host-load drift.
PIN=$(pick_pin_cpus "$SPEED_SMP")
[ -n "$PIN" ] && echo "abwords: pinning SMP=$SPEED_SMP to cpus $PIN" >&2

CPU_FAIL=0
BASE_WORDS="nosched noproc nofs"
for i in $(seq 1 "$RUNS"); do
    if [ $((i % 2)) -eq 1 ]; then
        run_osum_boot "$KERNEL_A" "$W/disk.img" "$BASE_WORDS $WORDS_A" "$OUT/a" "$i" "$W" "$PIN" || CPU_FAIL=1
        run_osum_boot "$KERNEL_B" "$W/disk.img" "$BASE_WORDS $WORDS_B" "$OUT/b" "$i" "$W" "$PIN" || CPU_FAIL=1
    else
        run_osum_boot "$KERNEL_B" "$W/disk.img" "$BASE_WORDS $WORDS_B" "$OUT/b" "$i" "$W" "$PIN" || CPU_FAIL=1
        run_osum_boot "$KERNEL_A" "$W/disk.img" "$BASE_WORDS $WORDS_A" "$OUT/a" "$i" "$W" "$PIN" || CPU_FAIL=1
    fi
done
[ "$CPU_FAIL" = 0 ] || exit 1
python3 tools/speedcmp/abreport.py "$OUT/a" "$OUT/b"
