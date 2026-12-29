#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: iwlpkg-qu.sh <output-dir>}"
. tools/lib/tmpdir.sh
W=$(mktemp -d)
osum_tmp_guard "" "$W"
export IWL_FW_ROWS="fw-iwlwifi-8265 fw-iwlwifi-qu-b0 fw-iwlwifi-qu-c0 fw-iwlwifi-quz-a0"
bash compat/linuxkpi/iwlmod.sh "$W/m" > "$W/mod.txt"
QU_MATCHES=$'pci 8086:24fd\npci 8086:a0f0\npci 8086:43f0\npci 8086:34f0\npci 8086:3df0\npci 8086:4df0\npci 8086:02f0\npci 8086:06f0'
mkdir -p "$OUT/firmware"
bash compat/linuxkpi/wifipack.sh "$W/m/linuxkpiwifi.omod" "$W/m/iwlwifi.omod" "$OUT" lkpi-iwlwifi "$QU_MATCHES" "$(cat "$W/m/iwlwifi.fw")" > /dev/null
cp "$W/m/fw/"* "$OUT/firmware/"
echo "$OUT/lkpi-iwlwifi"
