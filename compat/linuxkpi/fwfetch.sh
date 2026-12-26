#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# fwfetch.sh <driver> <empty-output-dir>: fetch every firmware blob fw-<driver>.txt lists and print one path per line.
set -euo pipefail
cd "$(dirname "$0")/../.."
DRIVER="${1:?usage: fwfetch.sh <driver> <empty-output-dir>}"
OUT="${2:?usage: fwfetch.sh <driver> <empty-output-dir>}"
LIST="compat/linuxkpi/fw-$DRIVER.txt"
[ -r "$LIST" ] || { echo "fwfetch: $LIST missing" >&2; exit 2; }
while IFS= read -r row; do
	file=$(awk -F'\t' -v d="$row" 'NR>1 && $1==d { print $5 }' compat/linuxkpi/sources.tsv)
	if [ -n "${LKPI_FW_CACHE:-}" ] && [ -r "$LKPI_FW_CACHE/$file" ]; then
		LKPI_FW_SOURCE="$LKPI_FW_CACHE/$file" bash compat/linuxkpi/fetch.sh "$row" "$OUT/$row"
	else
		bash compat/linuxkpi/fetch.sh "$row" "$OUT/$row"
	fi
done < "$LIST"
