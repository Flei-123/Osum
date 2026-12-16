#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the fake gcbridge driver as a signed store package: the shim (with the GEM bridge and the kernel adapter) plus
# fakegc.c. Needs no Linux source. Extra arguments are compiler flags for fakegc.c (the gate builds a variant with them).
set -euo pipefail
cd "$(dirname "$0")/../../../.."
OUT="${1:?usage: build.sh <output-dir> [cflags-for-fakegc...]}"
shift
SHIM=compat/linuxkpi/shim
. compat/linuxkpi/flags.sh
lkpi_flags "$SHIM"
mkdir -p "$OUT"
objs=()
for name in $LKPI_SHIM_SOURCES drm_gem_bridge drm_gc_kernel; do
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$SHIM/src/$name.c" -o "$OUT/$name.o"
	objs+=("$OUT/$name.o")
done
ld -r -o "$OUT/linuxkpi.o" "${objs[@]}"
"$LKPI_CC" "${LKPI_CFLAGS[@]}" "$@" -c compat/linuxkpi/gembridge/qemu/fakegc.c -o "$OUT/fakegc.o"
"$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$SHIM/driver/drvmain.c" -o "$OUT/drvmain.o"
ld -r -o "$OUT/fakegc_drv.o" "$OUT/fakegc.o" "$OUT/drvmain.o"
python3 -I compat/linuxkpi/closure.py --header "$SHIM/include/osum/osum_if.h" --ksym kernel/lib/ksym.fi \
	"$OUT/linuxkpi.o" "$OUT/fakegc_drv.o"
python3 -I tools/module/mkomod.py build "$OUT/linuxkpi.o" "$OUT/linuxkpi.omod" --name linuxkpi --abi 1
python3 -I tools/module/mkomod.py build "$OUT/fakegc_drv.o" "$OUT/fakegc_drv.omod" --name fakegc --abi 1
python3 -I tools/drvstore/mkpkg.py build "$OUT/pkg" --name lkpi-fakegc --module "$OUT/fakegc_drv.omod" \
	--requires "$OUT/linuxkpi.omod" --tier compat --rank 5 --rights pci-cfg,mmio,irq,dma --match "pci 1b36:0005"
