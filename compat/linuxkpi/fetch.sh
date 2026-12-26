#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
DRIVER="${1:?usage: fetch.sh <driver> <empty-output-dir>}"
OUT="${2:?usage: fetch.sh <driver> <empty-output-dir>}"
TSV="${LKPI_SOURCES:-compat/linuxkpi/sources.tsv}"
row=$(awk -F'\t' -v d="$DRIVER" 'NR>1 && $1==d' "$TSV")
[ -n "$row" ] || { echo "fetch: unknown driver $DRIVER" >&2; exit 2; }
IFS=$'\t' read -r _ version url tsha file fsha spdx _ _ <<<"$row"
case "$OUT" in "$(pwd)"/*) echo "fetch: output must be outside the repository" >&2; exit 2;; esac
mkdir -p "$OUT"
[ -z "$(ls -A "$OUT")" ] || { echo "fetch: output directory not empty" >&2; exit 2; }
if [ "$tsha" = "-" ]; then
	mkdir -p "$OUT/src"
	target="$OUT/src/$file"
	# LKPI_FW_SOURCE: a copy already on disk; the sha256 pin below decides whether it is the same file.
	if [ -n "${LKPI_FW_SOURCE:-}" ]; then
		cp "$LKPI_FW_SOURCE" "$target"
	else
		case "$url" in
			local:*) cp "${url#local:}" "$target" ;;
			*) curl -fsSL -o "$target" "$url" ;;
		esac
	fi
	echo "$fsha  $target" | sha256sum -c --quiet - || { rm -f "$target"; echo "fetch: file sha256 mismatch" >&2; exit 3; }
	echo "$target"
	exit 0
fi
TARBALL="$OUT/linux-$version.tar.xz"
if [ -n "${LINUXKPI_TARBALL:-}" ]; then cp "$LINUXKPI_TARBALL" "$TARBALL"; else curl -fsSL -o "$TARBALL" "$url"; fi
echo "$tsha  $TARBALL" | sha256sum -c --quiet - || { rm -f "$TARBALL"; echo "fetch: tarball sha256 mismatch" >&2; exit 3; }
mkdir -p "$OUT/src"
IFS=, read -r -a members <<<"${file%/}"
extract=(); for m in "${members[@]}"; do extract+=("linux-$version/$m"); done
tar -xJf "$TARBALL" -C "$OUT/src" --strip-components=1 "${extract[@]}" "linux-$version/LICENSES/preferred/GPL-2.0"
# A member list (files and/or dir trees) is pinned by one hash over every regular file below the members.
case "$file" in
	*/|*,*) got=$(cd "$OUT/src" && find "${members[@]%/}" -type f | LC_ALL=C sort | xargs sha256sum | sha256sum | cut -d' ' -f1)
		[ "$got" = "$fsha" ] || { echo "fetch: tree sha256 mismatch" >&2; exit 3; } ;;
	*) echo "$fsha  $OUT/src/$file" | sha256sum -c --quiet - || { echo "fetch: file sha256 mismatch" >&2; exit 3; } ;;
esac
# Sets of several members are headers or multi-tree sources: never patched, rooted at the extraction directory.
case "$file" in *,*) echo "$OUT/src"; exit 0 ;; esac
for p in compat/linuxkpi/patches/"$DRIVER"/*.patch; do
	[ -e "$p" ] || continue
	patch -s -p1 -d "$OUT/src" <"$p" >&2 || { echo "fetch: patch $p failed" >&2; exit 4; }
done
echo "$OUT/src/${file%/}"
