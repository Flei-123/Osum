#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Ratchet: files that draw symbols outside fUi ds_icons/ds_symbol.
#
#   bash tools/symbols/count.sh [--root DIR] [--strict] [--list]
#
# Scans every .fi under kernel/ and lib/ recursively against ways.tsv.
# Red when a file not listed in known.txt matches (a new special path) or
# the count rises above known.txt. --strict: red on any match (target 0).
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
STRICT=0
LIST=0
while [ $# -gt 0 ]; do
    case $1 in
        --root) ROOT=$2; shift ;;
        --strict) STRICT=1 ;;
        --list) LIST=1 ;;
        *) echo "usage: count.sh [--root DIR] [--strict] [--list]" >&2; exit 2 ;;
    esac
    shift
done

findings() {
    local name regex
    grep -v '^#' "$HERE/ways.tsv" | while IFS=$'\t' read -r name regex; do
        [ -n "$name" ] || continue
        (cd "$ROOT" && grep -rlaE --include='*.fi' "$regex" kernel lib 2>/dev/null) | sed "s|^|$name\t|"
    done | sort -u
}

found=$(findings)
files=$(printf '%s\n' "$found" | cut -f2 | sed '/^$/d' | sort -u)
count=$(printf '%s\n' "$files" | sed '/^$/d' | wc -l)
known=$(grep -v '^#' "$HERE/known.txt" | sed '/^$/d' | sort -u)
known_n=$(printf '%s\n' "$known" | sed '/^$/d' | wc -l)
new=$(comm -23 <(printf '%s\n' "$files" | sed '/^$/d') <(printf '%s\n' "$known" | sed '/^$/d'))

[ $LIST -eq 1 ] && printf '%s\n' "$found"
printf 'symbol_paths_outside_ds_icons=%s known=%s\n' "$count" "$known_n"
if [ -n "$new" ]; then
    echo "FAIL new symbol drawing path outside fUi ds_icons (use fui.ds_symbol / fui.ds_icons):"
    printf '  %s\n' $new
    exit 1
fi
if [ "$count" -gt "$known_n" ]; then
    echo "FAIL count above baseline"
    exit 1
fi
if [ $STRICT -eq 1 ] && [ "$count" -gt 0 ]; then
    echo "FAIL strict: $count files still draw symbols outside fUi"
    exit 1
fi
echo "PASS"
