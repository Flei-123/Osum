#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the fake gcbridge driver as a signed store package <output-dir>/pkg/lkpi-fakegc: the DRM base module plus the driver.
# Env: see compat/linuxkpi/build.sh.
set -euo pipefail
cd "$(dirname "$0")/../../../.."
OUT="${1:?usage: build.sh <output-dir>}"
bash compat/linuxkpi/build.sh "$OUT" fakegc
python3 -I tools/drvstore/mkpkg.py build "$OUT/pkg" --name lkpi-fakegc --module "$OUT/fakegc_drv.omod" \
	--requires "$OUT/linuxkpi.omod" --tier compat --rank 5 --rights pci-cfg,mmio,irq,dma --match "pci 1b36:0005"
