#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Dev loop of the DRM ladders: the first compiler error of every unit, in about a minute instead of a full treeprobe run.
# Usage: firsterr.sh <ladder> <out.tsv> [prev.tsv]   (run it through /root/jarvis/bin/heavy, it compiles in parallel)
#   out.tsv   "<unit>\t<first error>" for every unit of the ladder; an empty error means the unit compiles
#   prev.tsv  an earlier out.tsv: only its failing units are compiled again, the others stay compiled
# Environment: LKPI_TREE = an already fetched and verified tree (default: fetched by hash), LKPIDRM_JOBS = parallel compiles.
# Summarise the result with errhist.py; the numbers that count stay those of ladder.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
LADDER=${1:?ladder (drmcore, i915, amdgpu)}; OUT=${2:?out.tsv}; PREV=${3:-}
. compat/linuxkpi/flags.sh
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
TREE=${LKPI_TREE:-$(bash compat/linuxkpi/fetch.sh "$(lkpi_source_row "$LADDER")" "$W/fetch")}
[ -n "$TREE" ] || { echo "no tree" >&2; exit 2; }
mkdir -p "$W/inc"; LKPI_INC="$W/inc"
lkpi_flags compat/linuxkpi/shim
lkpi_driver_flags "$LADDER"
lkpi_stage_drm_headers "$TREE" "$W/stage"
lkpi_tree_flags "$LADDER" "$TREE" "$W/stage"
# The worker function runs in a fresh shell per unit; arrays only survive as a sourced declaration.
declare -p LKPI_FPU_UNITS LKPI_PRE_FLAGS LKPI_CFLAGS LKPI_DRIVER_FLAGS LKPI_TREE_FLAGS LKPI_INC LKPI_CC > "$W/env.sh"
if [ -n "$PREV" ]; then awk -F'\t' '$2 != "" {print $1}' "$PREV" > "$W/todo"; else cp "compat/linuxkpi/units/$LADDER.txt" "$W/todo"; fi
export TREE W
first_error() {
	. "$W/env.sh"
	local err
	local out rc err
	# Same flags as treeprobe.py (unit directory and tree root as -I), and the exit code decides, not the text.
	lkpi_unit_cflags "$1"
	out=$("$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_UNIT_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" "-I$LKPI_INC" \
		"-I$(dirname "$TREE/$1")" "-I$TREE" -fsyntax-only "$TREE/$1" 2>&1)
	rc=$?
	err=$(printf '%s\n' "$out" | grep -m1 -E 'error|fatal' | cut -c1-300)
	[ "$rc" -eq 0 ] || [ -n "$err" ] || err="exit $rc without a diagnostic"
	[ "$rc" -eq 0 ] && err=""
	printf '%s\t%s\n' "$1" "$err"
}
export -f first_error lkpi_unit_cflags
xargs -a "$W/todo" -P "${LKPIDRM_JOBS:-8}" -I{} bash -c 'first_error {}' > "$W/new.tsv"
if [ -n "$PREV" ]; then
	awk -F'\t' 'NR == FNR { new[$1] = $2; next } { print $1 "\t" (($1 in new) ? new[$1] : "") }' "$W/new.tsv" "$PREV" > "$OUT"
else
	sort "$W/new.tsv" > "$OUT"
fi
echo "$LADDER: $(awk -F'\t' '$2 != ""' "$OUT" | wc -l) of $(wc -l < "$OUT") units still fail ($OUT)"
