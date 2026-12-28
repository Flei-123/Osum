#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
DRIVER="${1:?usage: treeprobe.sh <driver> <report.json>}"
JSON="${2:?usage: treeprobe.sh <driver> <report.json>}"
SHIM="${LKPI_SHIM:-compat/linuxkpi/shim}"
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
. tools/lib/tmpdir.sh
W=$(mktemp -d)
osum_tmp_guard "" "$W"
lkpi_fetch_headers "$DRIVER" "$W/hdr"
lkpi_flags "$SHIM"
lkpi_driver_flags "$DRIVER"
# LKPI_TREE: a tree the caller already fetched and verified (the three DRM ladders share one extraction).
TREE=${LKPI_TREE:-$(bash compat/linuxkpi/fetch.sh "$(lkpi_source_row "$DRIVER")" "$W/fetch")}
case "$DRIVER" in drmcore|i915|amdgpu) lkpi_stage_drm_headers "$TREE" "$W/stage" ;; esac
lkpi_tree_flags "$DRIVER" "$TREE" "$W/stage"
# LKPI_KEEP_OBJS: keep the compiled objects in <dir>/shim and <dir>/units, so the link gate links exactly what the ladder measured.
OBJ=${LKPI_KEEP_OBJS:-$W/obj}
mkdir -p "$OBJ/shim" "$OBJ/units"
shim_args=()
# Symbols the shim defines are "provided" for the undefined-symbol closure.
case "$DRIVER" in iwlwifi|rtw89)
	for name in $LKPI_WIFI_MODULE_SOURCES; do
		"$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$SHIM/src/$name.c" -o "$OBJ/shim/$name.o"
		shim_args+=(--shim-obj "$OBJ/shim/$name.o")
	done ;;
esac
# rtw89_debug() and its mask live in a shim unit that needs the driver's headers; the closure must see them as provided.
if [ "$DRIVER" = rtw89 ]; then
	for unit in $LKPI_RTW89_SHIM_UNITS; do
		"$LKPI_CC" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" -I"$LKPI_INC" -I"$TREE" -c "$SHIM/driver/$unit.c" -o "$OBJ/shim/$unit.o"
		shim_args+=(--shim-obj "$OBJ/shim/$unit.o")
	done
fi
# The DRM runtime and the Linux DRM core provide symbols to the DRM ladders.
case "$DRIVER" in drmcore|i915|amdgpu)
	LKPI_SET_SHIM=$SHIM; LKPI_SET_TREE=$TREE
	lkpi_drm_runtime_objs "$OBJ/shim"
	for obj in "$OBJ/shim"/*.o; do shim_args+=(--shim-obj "$obj"); done ;;
esac
# drmbase.libs: Linux library units the DRM base module links in a real kernel (Kconfig selects); they are measured like
# driver units, so their definitions count only together with their own undefined symbols.
unit_args=(--units "compat/linuxkpi/units/$DRIVER.txt")
case "$DRIVER" in i915|amdgpu) unit_args+=(--units compat/linuxkpi/units/drmbase.libs) ;; esac
flag_args=()
for f in "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" "-I$LKPI_INC"; do flag_args+=("--flag=$f"); done
python3 -I compat/linuxkpi/treeprobe.py --tree "$TREE" "${unit_args[@]}" --cc "$LKPI_CC" \
	--fpu-units "$LKPI_FPU_UNITS" --jobs "${LKPI_JOBS:-4}" --json "$JSON" --obj-dir "$OBJ/units" "${flag_args[@]}" "${shim_args[@]}"
