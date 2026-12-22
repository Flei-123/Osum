#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the DRM base module and one Linux DRM driver on it, both checked and signed: <out>/linuxkpi.{o,omod}, <out>/<driver>_drv.{o,omod}.
# Env: LKPI_SHIM (shim directory), LKPI_TREE (tree the caller already verified), LKPI_BASE_OBJS (keep the base module's objects here).
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: build.sh <output-dir> [driver]}"
DRIVER="${2:-bochs}"
SHIM="${LKPI_SHIM:-compat/linuxkpi/shim}"
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
. tools/lib/tmpdir.sh
W=$(mktemp -d)
osum_tmp_guard "" "$W"
mkdir -p "$OUT"
case "$DRIVER" in
	bochs) kind=unit; units=$LKPI_BOCHS_UNITS; entry=bochs_pci_driver ;;
	fakegc) kind=own; units=$LKPI_FAKEGC_SOURCES; entry=fakegc ;;
	*) echo "build: unknown driver $DRIVER" >&2; exit 2 ;;
esac
TREE=$(lkpi_drm_tree "$W")
lkpi_drm_setup "$DRIVER" "$SHIM" "$TREE" "$W/stage"
BASE=${LKPI_BASE_OBJS:-$W/base}
lkpi_drm_base_objs "$BASE"
lkpi_drm_link_base "$BASE" "$OUT/linuxkpi.o"
# shellcheck disable=SC2086 # a word list
lkpi_objs $kind "$W/drv" $units
lkpi_cc_drvmain "$W/drv/drvmain.o" "$entry"
ld -r -o "$OUT/${DRIVER}_drv.o" "$W/drv"/*.o
python3 -I compat/linuxkpi/closure.py --header "$SHIM/include/osum/osum_if.h" --ksym kernel/lib/ksym.fi \
	"$OUT/linuxkpi.o" "$OUT/${DRIVER}_drv.o"
python3 -I tools/module/mkomod.py build "$OUT/linuxkpi.o" "$OUT/linuxkpi.omod" --name linuxkpi --abi 1
python3 -I tools/module/mkomod.py build "$OUT/${DRIVER}_drv.o" "$OUT/${DRIVER}_drv.omod" --name "$DRIVER" --abi 1
