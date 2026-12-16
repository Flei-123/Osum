#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/exptransfer/stop.sh -- Explorer transfer: conflict dialog and cancel mid-job, verified on the guest disk.
#   /root/jarvis/bin/heavy bash tools/exptransfer/stop.sh
# Registered as gate exptransferstop (tools/qa/runners.tsv); slow (128 MB job), manual mode.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)

OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
BUILD_SHARED="$OUT/build"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

. tools/exptransfer/real_cases.sh
. tools/exptransfer/stop_cases.sh

dd if=/dev/zero bs=1024 count=48 of="$OUT/seed.bin" 2>/dev/null
dd if=/dev/zero bs=1M count="$BIG_BYTES_MB" of="$OUT/big.bin" 2>/dev/null

echo "== conflict dialog: Esc keeps the destination, Enter replaces =="
xfer_conflict_cases "${XFER_REBUILD:-0}"
echo "== cancel mid-job (copy): source intact, no complete copy =="
xfer_cancel_cases 0

echo "EXPTRANSFERSTOP: $pass passed, $fail failed"
[ "$fail" = 0 ]
