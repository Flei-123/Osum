#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: iwlmod.sh <output-dir> [shim-dir]}"
SHIM="${2:-compat/linuxkpi/shim}"
DRIVER=iwlwifi
. compat/linuxkpi/flags.sh
. tools/lib/tmpdir.sh
W=$(mktemp -d)
osum_tmp_guard "" "$W"
lkpi_fetch_headers "$DRIVER" "$W/hdr"
lkpi_flags "$SHIM"
lkpi_driver_flags "$DRIVER"
TREE=$(bash compat/linuxkpi/fetch.sh "$DRIVER" "$W/fetch")
mkdir -p "$OUT"
FW_ROWS="${IWL_FW_ROWS:-fw-iwlwifi-8265}"
FW_PINS=()
for row in $FW_ROWS; do
	if [ -n "${IWL_FW_FILE:-}" ]; then fw_file="$IWL_FW_FILE"; else fw_file=$(bash compat/linuxkpi/fetch.sh "$row" "$W/fw-$row"); fi
	mkdir -p "$OUT/fw"
	cp "$fw_file" "$OUT/fw/"
	FW_PINS+=("$(basename "$fw_file"):$(sha256sum "$fw_file" | cut -d' ' -f1):$(stat -c %s "$fw_file")")
done
mkdir -p "$W/fwinc"
python3 -I - "$W/fwinc/iwl_fwinfo.h" "${FW_PINS[@]}" <<'PY'
import sys
path = sys.argv[1]
entries = []
for pin in sys.argv[2:]:
    name, digest, size = pin.split(":")
    cap = (int(size) + 0xFFFFF) & ~0xFFFFF
    body = ", ".join("0x" + digest[i:i + 2] for i in range(0, 64, 2))
    entries.append('\t{ "%s", %d, { %s } },' % (name, cap, body))
open(path, "w").write("struct iwl_fw_pin {\n\tconst char *name;\n\tunsigned long cap;\n\tunsigned char hash[32];\n};\nstatic const struct iwl_fw_pin iwl_fw_pins[] = {\n%s\n};\n" % "\n".join(entries))
PY
shim_objs=(); drv_objs=()
DEBUG_FLAGS=()
PUMP_FLAGS=()
[ "${LKPI_IWL_PUMP:-1}" = 0 ] || PUMP_FLAGS=(-DLKPI_IWL_PUMP)
[ "${LKPI_IWL_DEBUG:-0}" != 1 ] || DEBUG_FLAGS=(-DCONFIG_IWLWIFI_DEBUG=1)
for name in $LKPI_WIFI_MODULE_SOURCES; do
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$SHIM/src/$name.c" -o "$W/shim_$name.o"
	shim_objs+=("$W/shim_$name.o")
done
if [ "${LKPI_IWL_DEBUG:-0}" = 1 ]; then
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" -DCONFIG_IWLWIFI_DEBUG=1 -DLKPI_IWL_DEBUG "${PUMP_FLAGS[@]}" -I"$LKPI_INC" -I"$W/fwinc" -I"$TREE/drivers/net/wireless/intel/iwlwifi" -I"$TREE" \
		-c "$SHIM/driver/iwl_drvmain.c" -o "$W/iwl_drvmain.o"
else
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" "${PUMP_FLAGS[@]}" -I"$W/fwinc" -c "$SHIM/driver/iwl_drvmain.c" -o "$W/iwl_drvmain.o"
fi
drv_objs+=("$W/iwl_drvmain.o")
pids=()
while read -r unit; do
	[ -n "$unit" ] || continue
	obj="$W/drv_${unit//\//_}.o"
	"$LKPI_CC" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" "${DEBUG_FLAGS[@]}" -I"$LKPI_INC" -I"$TREE/$(dirname "$unit")" -I"$TREE" \
		-c "$TREE/$unit" -o "$obj" &
	pids+=($!)
	drv_objs+=("$obj")
	if [ "${#pids[@]}" -ge "${LKPI_JOBS:-4}" ]; then wait "${pids[0]}"; pids=("${pids[@]:1}"); fi
done < "compat/linuxkpi/units/$DRIVER.txt"
for p in "${pids[@]}"; do wait "$p"; done
ld -r -o "$OUT/linuxkpiwifi.o" "${shim_objs[@]}"
ld -r -o "$OUT/iwlwifi.o" "${drv_objs[@]}"
strip --strip-debug "$OUT/linuxkpiwifi.o" "$OUT/iwlwifi.o"
ls -l "$OUT"/linuxkpiwifi.o "$OUT"/iwlwifi.o
size "$OUT"/linuxkpiwifi.o "$OUT"/iwlwifi.o
python3 -I compat/linuxkpi/closure.py --header "$SHIM/include/osum/osum_if.h" --ksym kernel/lib/ksym.fi \
	"$OUT/linuxkpiwifi.o" "$OUT/iwlwifi.o"
python3 -I tools/module/mkomod.py bauen "$OUT/linuxkpiwifi.o" "$OUT/linuxkpiwifi.omod" --name linuxkpiwifi --abi 1
python3 -I tools/module/mkomod.py bauen "$OUT/iwlwifi.o" "$OUT/iwlwifi.omod" --name iwlwifi --abi 1
for pin in "${FW_PINS[@]}"; do IFS=: read -r fw_name fw_hash _ <<<"$pin"; printf '%s:%s\n' "$fw_name" "$fw_hash"; done > "$OUT/iwlwifi.fw"
