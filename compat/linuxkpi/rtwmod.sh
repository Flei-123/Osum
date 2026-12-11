#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: rtwmod.sh <output-dir> [shim-dir]}"
SHIM="${2:-compat/linuxkpi/shim}"
DRIVER=rtw89
. compat/linuxkpi/flags.sh
. tools/lib/tmpdir.sh
W=$(mktemp -d)
osum_tmp_guard "" "$W"
lkpi_fetch_headers "$DRIVER" "$W/hdr"
lkpi_flags "$SHIM"
lkpi_driver_flags "$DRIVER"
TREE=$(bash compat/linuxkpi/fetch.sh "$DRIVER" "$W/fetch")
mkdir -p "$OUT"
FW_FILE="${RTW_FW_FILE:-$(bash compat/linuxkpi/fetch.sh fw-rtw8852b "$W/fw")}"
FW_NAME=$(basename "$FW_FILE")
FW_HASH=$(sha256sum "$FW_FILE" | cut -d' ' -f1)
FW_SIZE=$(stat -c %s "$FW_FILE")
mkdir -p "$W/fwinc"
python3 -I - "$W/fwinc/rtw_fwinfo.h" "$FW_NAME" "$FW_HASH" "$FW_SIZE" <<'PY'
import sys
path, name, digest, size = sys.argv[1:5]
cap = (int(size) + 0xFFFFF) & ~0xFFFFF
body = ", ".join("0x" + digest[i:i + 2] for i in range(0, 64, 2))
open(path, "w").write('#define RTW_FW_NAME "%s"\n#define RTW_FW_CAP %d\nstatic const unsigned char rtw_fw_hash[32] = { %s };\n' % (name, cap, body))
PY
shim_objs=(); drv_objs=()
for name in $LKPI_WIFI_MODULE_SOURCES; do
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$SHIM/src/$name.c" -o "$W/shim_$name.o"
	shim_objs+=("$W/shim_$name.o")
done
"$LKPI_CC" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" -I"$LKPI_INC" -I"$W/fwinc" -c "$SHIM/driver/rtw_drvmain.c" -o "$W/rtw_drvmain.o"
drv_objs+=("$W/rtw_drvmain.o")
# Shim units that use the driver's own types (state dump, pre-scan channel, debug sink) are built like driver units.
for unit in rtw_diag rtw_scan rtw_debug; do
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" -I"$LKPI_INC" -I"$TREE" -c "$SHIM/driver/$unit.c" -o "$W/$unit.o"
	drv_objs+=("$W/$unit.o")
done
pids=()
while read -r unit; do
	[ -n "$unit" ] || continue
	obj="$W/drv_${unit//\//_}.o"
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" -I"$LKPI_INC" -I"$TREE/$(dirname "$unit")" -I"$TREE" \
		-c "$TREE/$unit" -o "$obj" &
	pids+=($!)
	drv_objs+=("$obj")
	if [ "${#pids[@]}" -ge "${LKPI_JOBS:-4}" ]; then wait "${pids[0]}"; pids=("${pids[@]:1}"); fi
done < "compat/linuxkpi/units/$DRIVER.txt"
for p in "${pids[@]}"; do wait "$p"; done
ld -r -o "$OUT/linuxkpiwifi.o" "${shim_objs[@]}"
ld -r -o "$OUT/rtw89.o" "${drv_objs[@]}"
strip --strip-debug "$OUT/linuxkpiwifi.o" "$OUT/rtw89.o"
size "$OUT"/linuxkpiwifi.o "$OUT"/rtw89.o
python3 -I compat/linuxkpi/closure.py --header "$SHIM/include/osum/osum_if.h" --ksym kernel/lib/ksym.fi \
	"$OUT/linuxkpiwifi.o" "$OUT/rtw89.o"
python3 -I tools/module/mkomod.py build "$OUT/linuxkpiwifi.o" "$OUT/linuxkpiwifi.omod" --name linuxkpiwifi --abi 1
python3 -I tools/module/mkomod.py build "$OUT/rtw89.o" "$OUT/rtw89.omod" --name rtw89 --abi 1
printf '%s:%s\n' "$FW_NAME" "$FW_HASH" > "$OUT/rtw89.fw"
