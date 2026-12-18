#!/usr/bin/env bash
# Pointer script for csdbar.sh (CSD_STEPS=): rests the pointer on the close button (hover shot) and then on the
# maximize button. Verdict: tools/gtktheme/captionbuttons_check.py.
set -uo pipefail
OUT=${1:?outdir}
SOCK=${2:?monitor socket}
. "$(dirname "$0")/csdpointer.sh"
box idle
goto $((BX1 - CLOSE_BTN_FROM_RIGHT)) $((BY0 + CAPTION_MID_Y)); shot hover_close
goto $((BX1 - MAX_BTN_FROM_RIGHT)) $((BY0 + CAPTION_MID_Y)); shot hover_max
