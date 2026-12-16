#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Pointer/key script for tools/fxflick/run.sh (sourced through CSD_STEPS by csdbar.sh): a burst of screendumps while the
# start menu opens over Firefox (Win key) and while the pointer moves fast over the Firefox window.
set -uo pipefail
OUT=${1:?outdir}
SOCK=${2:?monitor socket}
. "$(dirname "$0")/../linuxapps/csdpointer.sh"
BURST=${FXFLICK_BURST:-40}
burst() {
    local n=0
    while [ "$n" -lt "$BURST" ]; do mon "screendump $OUT/$1-$(printf %02d $n).ppm"; n=$((n + 1)); done
}
# Fast pointer: 30-px hops back and forth, as fast as the monitor accepts them.
wiggle() {
    local n=0
    while [ "$n" -lt 400 ]; do mon "mouse_move 30 0"; mon "mouse_move -30 0"; n=$((n + 1)); done
}
# The window box comes from wayd's own line: a bounding box of the screenshot also catches the desktop around it.
read -r BX0 BY0 BX1 BY1 < <(tr -cd '\11\12\40-\176' < "$OUT/ser.txt" \
    | sed -n 's/.*wayd: window c=0 x=\([0-9]*\) y=\([0-9]*\) .* w=\([0-9]*\) h=\([0-9]*\).*/\1 \2 \3 \4/p' | head -1 \
    | awk '{print $1, $2, $1 + $3, $2 + $4}')
echo "fxflick: box $BX0 $BY0 $BX1 $BY1" > "$OUT/fxflick.txt"
burst rest
mon "sendkey meta_l"
burst win
mon "sendkey esc"; sleep 4
goto $(((BX0 + BX1) / 2)) $(((BY0 + BY1) / 2))
burst still
wiggle & WP=$!
burst move
kill "$WP" 2>/dev/null; wait "$WP" 2>/dev/null
# r1717: the same hops over the empty part of the tab strip (CSD title bar), right of the only tab, so no hover
# highlight changes there and every A -> B -> A pixel is a repaint artefact of the toplevel area.
goto $(((BX0 + 3 * BX1) / 4)) $((BY0 + ${FXFLICK_TABSTRIP_DY:-18}))
wiggle & WP=$!
burst movetab
kill "$WP" 2>/dev/null; wait "$WP" 2>/dev/null
echo "fxflick: steps done" >> "$OUT/fxflick.txt"
