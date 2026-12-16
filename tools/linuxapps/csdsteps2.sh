#!/usr/bin/env bash
# Pointer script for csdbar.sh (CSD_STEPS=): double click on free tab strip space maximizes and restores.
set -uo pipefail
OUT=${1:?outdir}
SOCK=${2:?monitor socket}
. "$(dirname "$0")/csdpointer.sh"
CAPTION_MID_Y=22        # button row centre below the window top
FREE_STRIP_X=700        # right of the single tab, left of the buttons
dblclick() { mon "mouse_button 1"; sleep 0.1; mon "mouse_button 0"; sleep 0.1; mon "mouse_button 1"; sleep 0.1; mon "mouse_button 0"; sleep 5; }
box idle
goto $((BX0 + FREE_STRIP_X)) $((BY0 + CAPTION_MID_Y)); dblclick; shot dbl_max
goto $((BX0 + FREE_STRIP_X)) $((BY0 + CAPTION_MID_Y)); dblclick; shot dbl_restore
