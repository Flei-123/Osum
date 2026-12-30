#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/speedcmp/common.sh
. tools/lib/smpwords.sh
OUT=${1:?outdir}; BENCH=${2:?bench binary}
mkdir -p "$OUT"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT

if [ -n "${SPEED_KERNEL:-}" ]; then
    cp "$SPEED_KERNEL" "$W/k.mb"
else
    bash tools/build-kernel.sh "$W/k.mb" --stufe "${SPEED_STUFE:-0}" > "$W/kernel.log" 2>&1 || { tail -8 "$W/kernel.log" >&2; exit 1; }
    [ -n "${SPEED_KERNEL_OUT:-}" ] && cp "$W/k.mb" "$SPEED_KERNEL_OUT"
fi

# The disk does not depend on the kernel, so rounds.sh builds it once.
DISK=${SPEED_OSUM_DISK:-$W/disk.img}
if [ ! -s "$DISK" ]; then
    build_osum_disk "$ROOT" "$BENCH" "$W" "$W/new.img" && mv "$W/new.img" "$DISK" || exit 1
fi

CPU_FAIL=0
for i in $(seq 1 "$SPEED_RUNS"); do
    run_osum_boot "$W/k.mb" "$DISK" "${SPEED_OSUM_WORDS-nosched noproc nofs}" "$OUT" "$i" "$W" "${SPEED_PIN_USE:-}" || CPU_FAIL=1
done
[ "$CPU_FAIL" = 0 ] || exit 1
