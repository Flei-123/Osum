#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/panelpreview/check.sh -- gate for the quick settings panel on the host (no QEMU, about 20 s): every page renders in dark
# and light, no page is taller than the screen allows, every style rule is known, and the panel is drawn by its style sheet only.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin PANELPREVIEW
T=$(mktemp -d)
trap 'rm -rf "$T"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PAGES="0 1 2 3 4 5"
PANEL_W=448; TALLEST=640     # kernel/user/qspanel/qpfit.fi
MANY=24                      # networks: more than the list has room for
FIRST_NETWORK=60             # qsnbase.K_NET0

for mode in dark light; do
    bash tools/panelpreview/run.sh mode=$mode out="$T/$mode" nets=$MANY $PAGES 1:$FIRST_NETWORK > "$T/$mode.log" 2>&1 \
        && ok "$mode: all pages rendered" || { bad "$mode: pages missing"; tail -5 "$T/$mode.log"; }
done

# `qs: geo` is written on every layout; the last one is what stands on the screen.
for p in $PAGES 1:$FIRST_NETWORK; do
    size=$(grep -a '^qs: geo ' "$T/dark/panel-$p.log" 2>/dev/null | tail -1 | sed -E 's/.* w=([0-9]+) h=([0-9]+).*/\1 \2/')
    read -r w h <<< "$size"
    [ "${w:-0}" = $PANEL_W ] && [ "${h:-0}" -gt 100 ] && [ "$h" -le $TALLEST ] && ok "page $p is $w x $h points" || bad "page $p: size '${size:-none}'"
done

lost=$(grep -ahE 'sheet_rule_overflow|stylesheet|fss:' "$T"/*/*.log | sort -u | head -3)
[ -z "$lost" ] && ok "the style sheet is taken whole" || bad "style sheet: $lost"

# Everything visible comes from page elements and panel.fss; the only painter left draws the live Wi-Fi, volume and battery signs.
OLD_WAYS='uidraw\.|uisurface\.|fuiscene\.(flat_tile|glass_tile|canvas2?|surface_[a-z]+|cv_[a-z_]+|plate_[a-z]+)\('
painters() { grep -rnE "$OLD_WAYS" "$@"; }
SOURCES="kernel/user/qs.fi kernel/user/qspanel kernel/user/qsnet.fi kernel/user/qsnet kernel/user/qsmix.fi kernel/user/qsmedia.fi"
found=$(painters $SOURCES | head -3)
[ -z "$found" ] && ok "no hand-painted control in the panel" || bad "painted by hand again: $found"
printf 'fn row() {\n    let _t: usize = fuiscene.flat_tile(bar, 1, 0, 10, 10, false, 0, cb)\n}\n' > "$T/old.fi"
painters "$T/old.fi" > /dev/null && ok "counter-proof: a painted tile is found" || bad "counter-proof: a painted tile was not found"

summary_emit "$pass" "$fail"
