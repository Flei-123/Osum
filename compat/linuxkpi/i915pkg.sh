#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# i915pkg.sh <output-dir>: the signed store package lkpi-i915 for every machine of match-i915.txt, with the pinned
# display firmware of each (fw-i915.txt: one sources.tsv row per blob). The modules are the same for all of them.
# Env: LKPI_FW_CACHE=<dir> takes a blob from there instead of the network; the pin is checked either way.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: i915pkg.sh <output-dir>}"
. tools/lib/tmpdir.sh
W=$(mktemp -d)
osum_tmp_guard "" "$W"
FW_FILES=$(bash compat/linuxkpi/fwfetch.sh i915 "$W/fw")
LKPI_FW_FILES="$FW_FILES" bash compat/linuxkpi/build.sh "$W/m" i915 > "$W/mod.txt" || { tail -20 "$W/mod.txt" >&2; exit 1; }
# shellcheck disable=SC2086 # a word list
bash compat/linuxkpi/pack.sh i915 "$W/m/linuxkpi.omod" "$W/m/i915_drv.omod" "$OUT" $FW_FILES
