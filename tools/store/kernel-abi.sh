#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: tools/store/kernel-abi.sh
#   Prints the kernel app ABI of this build stand (APP_ABI in kernel/lib/version.fi).
#   Store packages are stamped with it (`abi=`), see docs/APP-STORE-SPLIT.md.
set -euo pipefail
cd "$(dirname "$0")/../.."
abi=$(sed -n 's/^const APP_ABI: u64 = \([0-9][0-9]*\)$/\1/p' kernel/lib/version.fi)
[ -n "$abi" ] || { echo "kernel-abi: APP_ABI not found in kernel/lib/version.fi" >&2; exit 1; }
echo "$abi"
