#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
SHIM_OMOD="${1:?usage: wifipack.sh <linuxkpiwifi.omod> <driver.omod> <outdir> [name] [match] [fw name:sha256]}"
DRV_OMOD="$2"; OUT="$3"
NAME="${4:-lkpi-wififake}"
MATCHES="${5:-pci 1234:11e8}"
FW_LINES="${6:-}"
mkdir -p "$OUT"
fw_args=()
while IFS= read -r fw; do
	[ -z "$fw" ] || fw_args+=(--fw "$fw")
done <<<"$FW_LINES"
match_args=()
while IFS= read -r match; do
	[ -z "$match" ] || match_args+=(--match "$match")
done <<<"$MATCHES"
python3 -I tools/drvstore/mkpkg.py build "$OUT" --name "$NAME" --module "$DRV_OMOD" --requires "$SHIM_OMOD" \
	--tier compat --rank 5 --rights pci-cfg,mmio,irq,dma,fw "${match_args[@]}" "${fw_args[@]}"
# Fail the build here instead of on the device: signature, manifest lint and member files must check out.
[ "$(python3 -I tools/drvstore/mkpkg.py check "$OUT/$NAME")" = OK ] || { echo "wifipack: package $NAME failed mkpkg check" >&2; exit 1; }
