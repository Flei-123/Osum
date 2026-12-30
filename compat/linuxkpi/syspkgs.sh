#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# syspkgs.sh <output-dir>: every driver package a system stand carries (publish_system.py --drivers), built from
# this checkout. A device only renews the ones it has, so a package missing here goes stale on devices.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: syspkgs.sh <output-dir>}"
mkdir -p "$OUT"
bash compat/linuxkpi/wifipkgs.sh "$OUT"
for driver in i915 amdgpu; do
	# A driver with unresolved symbols cannot load; it joins the stand once its ratchet reaches zero.
	if ! grep -qx 'undefined_max=0' "compat/linuxkpi/units/$driver.ratchet"; then
		echo "syspkgs: $driver does not link yet, not shipped" >&2
		continue
	fi
	bash compat/linuxkpi/drmpkg.sh "$driver" "$OUT"
done
bash tools/thc/build.sh "$OUT"
