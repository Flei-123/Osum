#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# i915pkg.sh <output-dir>: the signed store package lkpi-i915 for Kaby Lake GT2 (match-i915.txt) with its pinned DMC.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: i915pkg.sh <output-dir>}"
. tools/lib/tmpdir.sh
W=$(mktemp -d)
osum_tmp_guard "" "$W"
FW_FILE=$(bash compat/linuxkpi/fetch.sh fw-i915-kbl-dmc "$W/fw")
LKPI_FW_FILES="$FW_FILE" bash compat/linuxkpi/build.sh "$W/m" i915 > "$W/mod.txt" || { tail -20 "$W/mod.txt" >&2; exit 1; }
bash compat/linuxkpi/pack.sh i915 "$W/m/linuxkpi.omod" "$W/m/i915_drv.omod" "$OUT" "$FW_FILE"
