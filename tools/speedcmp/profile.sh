#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Where does the kernel spend its time in ONE speed test? Samples rip and the frame chain through the QEMU monitor.
# Usage: profile.sh <kernel.mb> <test> [seconds] [top]
set -uo pipefail
cd "$(dirname "$0")/../.."
: "${1:?kernel.mb}"; KERNEL=$(realpath "$1"); TEST=${2:?test name}; SECS=${3:-8}; TOP=${4:-25}
[ -s "$KERNEL.elf" ] || { echo "profile: $KERNEL.elf missing (symbols)" >&2; exit 2; }
. tools/speedcmp/common.sh
W=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$W"' EXIT
build_bench "$PWD" "$W/speedbench" || exit 1
export SPEED_SMP=1 SPEED_RUNS=1 SPEED_ONLY=$TEST SPEED_MIN_MS=$((SECS * 1000 + 2000)) SPEED_MONITOR=$W/mon.sock SPEED_KERNEL=$KERNEL
PIN=$(pick_pin_cpus 1)
${PIN:+taskset -c "$PIN"} bash tools/speedcmp/osum.sh "$W/out" "$W/speedbench" 2> "$W/osum.log" & RUN=$!
# Everything before this line is boot and test setup.
until grep -aqs "^B $TEST" "$W/out/osum-1.raw"; do
    kill -0 "$RUN" 2>/dev/null || { cat "$W/osum.log" >&2; exit 1; }
    sleep 0.2
done
python3 tools/speedcmp/sample.py "$W/mon.sock" "$W/samples.txt" "$SECS" 1
echo "== $TEST: $(wc -l < "$W/samples.txt") samples"
python3 tools/speedcmp/report.py "$W/samples.txt" "$KERNEL.elf" "$TOP" 0 0
python3 tools/speedcmp/stacks.py "$W/samples.txt" "$KERNEL.elf" "${PROFILE_STACKS:-12}" 0 7
if [ -n "${PROFILE_RIPS:-}" ]; then awk '{print $4}' "$W/samples.txt" | sort | uniq -c | sort -rn | head -"$PROFILE_RIPS"; fi
