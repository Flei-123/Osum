#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
DRIVER="${1:?usage: treeprobe.sh <driver> <report.json>}"
JSON="${2:?usage: treeprobe.sh <driver> <report.json>}"
SHIM="${LKPI_SHIM:-compat/linuxkpi/shim}"
. compat/linuxkpi/flags.sh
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
shim_args=()
# Symbols the shim defines are "provided" for the undefined-symbol closure: the Wi-Fi module set for the Wi-Fi drivers,
# the DRM shim for the DRM ladders.
case "$DRIVER" in drmcore|i915|amdgpu) closure_sources=$LKPI_DRM_CLOSURE_SOURCES ;; *) closure_sources=$LKPI_WIFI_MODULE_SOURCES ;; esac
for name in $closure_sources; do
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$SHIM/src/$name.c" -o "$W/$name.o"
	shim_args+=(--shim-obj "$W/$name.o")
done
# rtw89_debug() and its mask live in a shim unit that needs the driver's headers; the closure must see them as provided.
if [ "$DRIVER" = rtw89 ]; then
	for unit in $LKPI_RTW89_SHIM_UNITS; do
		"$LKPI_CC" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" -I"$LKPI_INC" -I"$TREE" -c "$SHIM/driver/$unit.c" -o "$W/$unit.o"
		shim_args+=(--shim-obj "$W/$unit.o")
	done
fi
# The DRM runtime (ww_mutex, kv*, rcu) provides symbols to the DRM ladders; it is built against the same real headers as the units.
case "$DRIVER" in drmcore|i915|amdgpu)
	for unit in $LKPI_DRM_RT_UNITS; do
		"$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRM_RT_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" -c "$SHIM/drmrt/$unit.c" -o "$W/rt_$unit.o"
		shim_args+=(--shim-obj "$W/rt_$unit.o")
	done
	for unit in $LKPI_DRM_RT_TREE_UNITS; do
		"$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" -I"$LKPI_INC" -I"$TREE/lib" -I"$TREE" -c "$TREE/$unit" -o "$W/tree_$(basename "$unit" .c).o"
		shim_args+=(--shim-obj "$W/tree_$(basename "$unit" .c).o")
	done ;;
esac
# <driver>.libs: Linux library units the driver module links in a real kernel (Kconfig selects); they are measured like
# driver units, so their definitions count only together with their own undefined symbols.
unit_args=(--units "compat/linuxkpi/units/$DRIVER.txt")
[ ! -f "compat/linuxkpi/units/$DRIVER.libs" ] || unit_args+=(--units "compat/linuxkpi/units/$DRIVER.libs")
flag_args=()
for f in "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" "-I$LKPI_INC"; do flag_args+=("--flag=$f"); done
python3 -I compat/linuxkpi/treeprobe.py --tree "$TREE" "${unit_args[@]}" --cc "$LKPI_CC" \
	--jobs "${LKPI_JOBS:-4}" --json "$JSON" "${flag_args[@]}" "${shim_args[@]}"
