#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Prints one "dst=src" image argument per pinned WLAN firmware file found in the cache (HP EliteBook, Intel 8265).
# The blob is never in git: it comes from a cache file and must match its SHA-256 pin. Intel's licence text travels with it
# (docs/WLAN-8265.md section 3). Env: WLAN_FW_FILE, WLAN_FW_LIC.
set -uo pipefail
FILE=${WLAN_FW_FILE:-/root/fw-cache/iwlwifi-8265-36.ucode}
PIN=1336afcd028ed094d1fe33893c84c273bb5711be52970040344a75a12f276d56
LIC=${WLAN_FW_LIC:-/root/fw-cache/LICENCE.iwlwifi_firmware}
DEST=/lib/firmware/intel/iwlwifi
[ -r "$FILE" ] || { echo "wlanfw: $FILE not readable" >&2; exit 0; }
[ "$(sha256sum "$FILE" | cut -d' ' -f1)" = "$PIN" ] || { echo "wlanfw: $FILE does not match its pin" >&2; exit 0; }
echo "$DEST/iwlwifi-8265-36.ucode=$FILE"
[ -r "$LIC" ] && echo "$DEST/LICENCE.iwlwifi_firmware=$LIC"
exit 0
