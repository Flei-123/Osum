#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wallgen/run.sh -- gate for lib/wallgen: every style renders, is opaque and not flat; bad recipes are refused;
# every shipped recipe (assets/wallpapers/*.wall) is accepted.
#
#   bash tools/wallgen/run.sh                 the gate
#   bash tools/wallgen/run.sh preview OUT.png  contact sheet of all shipped recipes
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
. "$ROOT/tools/lib/firnenv.sh"
CC=$FIRNC
[ -x "$CC" ] || { echo "compiler missing: $CC" >&2; exit 1; }
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT

"$CC" -o "$D/dump" tools/wallgen/dump.fi > "$D/dump.err" 2>&1 || { echo "FAIL dump: compile"; head -5 "$D/dump.err"; exit 1; }
cat assets/wallpapers/*.wall > "$D/recipes"

if [ "${1:-}" = preview ]; then
    "$D/dump" < "$D/recipes" > "$D/frames" || { echo "FAIL dump: exit $?"; exit 1; }
    python3 tools/wallgen/preview.py "$D/frames" "${2:?output png}" 2
    exit $?
fi

fail=0
"$CC" -o "$D/render_all" tests/wallgen/render_all.fi > "$D/t.err" 2>&1 || { echo "FAIL render_all: compile"; head -5 "$D/t.err"; exit 1; }
"$D/render_all" || fail=1
n_recipes=$(ls assets/wallpapers/*.wall | wc -l)
"$D/dump" < "$D/recipes" > "$D/frames" || { echo "FAIL shipped recipes: exit $?"; fail=1; }
want=$((n_recipes * 480 * 270 * 4))
got=$(stat -c %s "$D/frames")
[ "$got" = "$want" ] && echo "wallgen: $n_recipes shipped recipes PASS" || { echo "FAIL shipped recipes: $got of $want bytes"; fail=1; }
[ "$fail" = 0 ]
