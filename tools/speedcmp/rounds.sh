#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Back-to-back rounds of several Osum kernels and Linux on the same pinned CPUs.
# A loaded host drifts by the minute: comparing within a round is what keeps the ratios stable.
# Usage: rounds.sh <outdir> <rounds> name=kernel.mb [name=kernel.mb ...]
set -uo pipefail
cd "$(dirname "$0")/../.."
: "${1:?outdir}"; ROUNDS=${2:?rounds}; OUT=$(realpath -m "$1"); shift 2
[ $# -gt 0 ] || { echo "rounds: no kernel given" >&2; exit 2; }
export SPEED_SMP=${SPEED_SMP:-1} SPEED_RUNS=1
CACHE=${SPEEDCMP_CACHE:-/root/abbilder/speedcmp-cache}
. tools/speedcmp/common.sh
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
build_bench "$PWD" "$W/speedbench" || exit 1
mkdir -p "$OUT"
export SPEED_LINUX_PREP="$W/linux" SPEED_OSUM_DISK="$W/osum.img"

# Osum has no Spectre mitigations, so linux-off is the like-for-like side and linux-default what a user gets.
boot() {
    local name=$1 kernel=$2 round=$3 side=osum
    local -a pin=()
    [ -n "$PIN" ] && pin=(taskset -c "$PIN")
    rm -rf "$W/one"; mkdir -p "$W/one" "$OUT/$name"
    echo "$(date +%T) round=$round $name cpus=${PIN:-any} load=$(cut -d' ' -f1 /proc/loadavg)" >> "$OUT/load.log"
    case "$name" in
        linux-default) side=linux; "${pin[@]}" bash tools/speedcmp/linux.sh "$W/one" "$W/speedbench" "$CACHE/debian.qcow2" ;;
        linux-off) side=linux; LINUX_WORDS=mitigations=off "${pin[@]}" bash tools/speedcmp/linux.sh "$W/one" "$W/speedbench" "$CACHE/debian.qcow2" ;;
        *) SPEED_KERNEL=$kernel "${pin[@]}" bash tools/speedcmp/osum.sh "$W/one" "$W/speedbench" ;;
    esac || { echo "rounds: $name failed in round $round" >&2; return 1; }
    cp "$W/one/$side-1.txt" "$OUT/$name/$side-$round.txt"
}

SIDES=("$@" linux-off= linux-default=)
RC=0
for round in $(seq 1 "$ROUNDS"); do
    PIN=$(pick_pin_cpus "$SPEED_SMP")
    for offset in $(seq 0 $((${#SIDES[@]} - 1))); do
        entry=${SIDES[$(((offset + round) % ${#SIDES[@]}))]}
        boot "${entry%%=*}" "${entry#*=}" "$round" || RC=1
    done
done
python3 tools/speedcmp/roundsreport.py "$OUT" | tee "$OUT/report.txt"
exit "$RC"
