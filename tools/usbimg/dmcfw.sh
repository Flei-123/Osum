#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Prints one "dst=src" image argument per pinned Intel display DMC firmware file found in the cache (Tiger Lake, Surface Laptop 4).
# The blob is never in git: it comes from a cache file and must match its SHA-256 pin; Intel's licence text travels with it
# (licenses/texts/intel-i915-LICENSE.txt). Source: linux-firmware i915/tgl_dmc_ver2_12.bin and LICENSES/LICENSE.i915.
# Env: DMC_FW_FILE, DMC_FW_LIC.
set -uo pipefail
FILE=${DMC_FW_FILE:-/root/fw-cache/tgl_dmc_ver2_12.bin}
# The pin is the one of the lkpi-i915 package: one blob, one hash.
PIN=$(awk -F'\t' '$1=="fw-i915-tgl-dmc" { print $6 }' "$(dirname "$0")/../../compat/linuxkpi/sources.tsv")
LIC=${DMC_FW_LIC:-/root/fw-cache/LICENSE.i915}
DEST=/lib/firmware/i915
[ -r "$FILE" ] || { echo "dmcfw: $FILE not readable" >&2; exit 0; }
[ "$(sha256sum "$FILE" | cut -d' ' -f1)" = "$PIN" ] || { echo "dmcfw: $FILE does not match its pin" >&2; exit 0; }
echo "$DEST/tgl_dmc_ver2_12.bin=$FILE"
[ -r "$LIC" ] && echo "$DEST/LICENSE.i915=$LIC"
exit 0
