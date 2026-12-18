#!/usr/bin/env bash
# Pointer script for csdbar.sh: drag the tab strip, resize at the right edge, maximize and minimize with the
# Firefox buttons. Coordinates are for the 1280x800 guest screen and the 1204x712 window at (46,23).
set -uo pipefail
OUT=${1:?outdir}
SOCK=${2:?monitor socket}
. "$(dirname "$0")/csdpointer.sh"
DRAG_FROM_LEFT=800      # free tab strip space, right of the tabs
EDGE_INSET=2
box idle
goto $((BX0 + DRAG_FROM_LEFT)) $((BY0 + CAPTION_MID_Y)); press_move_release -30 40; shot moved; box moved
goto $((BX1 - EDGE_INSET)) $(((BY0 + BY1) / 2)); press_move_release -102 0; shot resized; box resized
goto $((BX1 - MAX_BTN_FROM_RIGHT)) $((BY0 + CAPTION_MID_Y)); click; shot maximized; box maximized
goto $((BX1 - MIN_BTN_FROM_RIGHT)) $((BY0 + CAPTION_MID_Y)); click; shot minimized
