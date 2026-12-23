#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Steps script for run.sh: resize at the right edge, drag the app's own title bar, maximize, minimize, restore from the
# taskbar and close. Window coordinates come from the environment (read them off app.png of a first run):
#   WIN="x0 y0 x1 y1"  BAR="drag_x bar_y max_x min_x close_x"  TASK="x y"   (screen 1024x768)
set -uo pipefail
OUT=${1:?outdir}
SOCK=${2:?monitor socket}
export CSD_SCREEN_W=1024 CSD_SCREEN_H=768
. "$(dirname "$0")/../linuxapps/csdpointer.sh"
read -r X0 Y0 X1 Y1 <<< "${WIN:?}"
read -r DRAG_X BAR_Y MAX_X MIN_X CLOSE_X <<< "${BAR:?}"
read -r TASK_X TASK_Y <<< "${TASK:?}"
DX=-12
DY=24
SHRINK=90
# A window without a server frame is grabbed just outside its edge (kernel/ui/wm/wmgripgeom.fi).
OUTSIDE=3
# Resize first: the drag does not move a window by exactly the pointer delta, so the edge is only known before it.
goto $((X1 + OUTSIDE)) $(((Y0 + Y1) / 2)); press_move_release "-$SHRINK" 0; shot resized
goto "$DRAG_X" "$BAR_Y"; press_move_release "$DX" "$DY"; shot moved
goto $((MAX_X + DX - SHRINK)) $((BAR_Y + DY)); click; shot maximized
goto "${MAXED_MIN_X:?}" "${MAXED_BAR_Y:?}"; click; shot minimized
goto "$TASK_X" "$TASK_Y"; click; shot restored
goto "${MAXED_CLOSE_X:?}" "$MAXED_BAR_Y"; click; shot closed
