#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the fake gcbridge driver as a signed store package <output-dir>/pkg/lkpi-<variant>: the DRM base module plus the driver.
# Variant fakegc (default) is a backend of the generic core, fakeuapi a render driver that serves /dev/dri itself.
# Env: see compat/linuxkpi/build.sh.
set -euo pipefail
cd "$(dirname "$0")/../../../.."
OUT="${1:?usage: build.sh <output-dir> [fakegc|fakeuapi]}"
VARIANT="${2:-fakegc}"
bash compat/linuxkpi/build.sh "$OUT" "$VARIANT"
python3 -I tools/drvstore/mkpkg.py build "$OUT/pkg" --name "lkpi-$VARIANT" --module "$OUT/${VARIANT}_drv.omod" \
	--requires "$OUT/linuxkpi.omod" --tier compat --rank 5 --rights pci-cfg,mmio,irq,dma --match "pci 1b36:0005" --match "pci 1af4:1110"
