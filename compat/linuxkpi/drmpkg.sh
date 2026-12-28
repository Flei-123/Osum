#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# drmpkg.sh <i915|amdgpu> <output-dir>: the signed store package lkpi-<driver> for every machine of match-<driver>.txt,
# with the pinned firmware of each (fw-<driver>.txt: one sources.tsv row per blob) and the licence those blobs are shipped
# under (row fw-license-<driver>). The modules are the same for all of the machines.
# Env: LKPI_FW_CACHE=<dir> takes a blob from there instead of the network; the pin is checked either way.
set -euo pipefail
cd "$(dirname "$0")/../.."
DRIVER="${1:?usage: drmpkg.sh <i915|amdgpu> <output-dir>}"
OUT="${2:?usage: drmpkg.sh <i915|amdgpu> <output-dir>}"
. tools/lib/tmpdir.sh
W=$(mktemp -d)
osum_tmp_guard "" "$W"
FW_FILES=$(bash compat/linuxkpi/fwfetch.sh "$DRIVER" "$W/fw")
LICENSE=$(bash compat/linuxkpi/fetch.sh "fw-license-$DRIVER" "$W/license")
LKPI_FW_FILES="$FW_FILES" bash compat/linuxkpi/build.sh "$W/m" "$DRIVER" > "$W/mod.txt" || { tail -20 "$W/mod.txt" >&2; exit 1; }
# shellcheck disable=SC2086 # a word list
pkg=$(bash compat/linuxkpi/pack.sh "$DRIVER" "$W/m/linuxkpi.omod" "$W/m/${DRIVER}_drv.omod" "$OUT" $FW_FILES)
cp "$LICENSE" "$pkg/"
echo "$pkg"
