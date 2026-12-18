#!/usr/bin/env bash
# Pointer script for csdbar.sh (CSD_STEPS=): the close button ends the window.
set -uo pipefail
OUT=${1:?outdir}
SOCK=${2:?monitor socket}
. "$(dirname "$0")/csdpointer.sh"
box idle
goto $((BX1 - CLOSE_BTN_FROM_RIGHT)) $((BY0 + CAPTION_MID_Y)); click; shot closed
