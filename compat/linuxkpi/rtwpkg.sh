#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: rtwpkg.sh <output-dir>}"
. tools/lib/tmpdir.sh
W=$(mktemp -d)
osum_tmp_guard "" "$W"
FW_FILE=$(bash compat/linuxkpi/fetch.sh fw-rtw8852b "$W/fw")
RTW_FW_FILE="$FW_FILE" bash compat/linuxkpi/rtwmod.sh "$W/m" > "$W/mod.txt"
mkdir -p "$OUT/firmware"
bash compat/linuxkpi/wifipack.sh "$W/m/linuxkpiwifi.omod" "$W/m/rtw89.omod" "$OUT" lkpi-rtw89 "$(cat compat/linuxkpi/units/rtw89.match)" "$(cat "$W/m/rtw89.fw")" > /dev/null
cp "$FW_FILE" "$OUT/firmware/"
echo "$OUT/lkpi-rtw89"
