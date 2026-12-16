#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fxflick/run.sh -- Firefox must not flicker while the start menu opens over it (Win key) or the pointer moves fast.
#
#   /root/jarvis/bin/heavy bash tools/fxflick/run.sh [firefox workdir from tools/linuxapps/prep-firefox.sh, default $FXFLICK_WD or /root/fxhp] [outdir]
#
# Boots real Firefox (tools/linuxapps/csdbar.sh) with desktop, taskbar and start menu, then tools/fxflick/steps.sh takes
# screendump bursts: at rest, right after the Win key, pointer still, pointer moving fast. judge.py fails a burst when a
# large part of the Firefox window returns to an earlier picture (A -> B -> A), e.g. the window flashing black.
# Counter-proof: run it on a commit before the wayd fix (blit_around); the `win` burst goes red (~850k px).
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:-${FXFLICK_WD:-/root/fxhp}}
OUT=${2:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
CSD_KARGS="desk ${FXFLICK_KARGS:-}" GUI_EXTRA="desktop taskbar launcher" CSD_STEPS=tools/fxflick/steps.sh \
    bash tools/linuxapps/csdbar.sh "$WD" "$OUT" > "$OUT/csdbar.log" 2>&1
grep -q "fxflick: steps done" "$OUT/fxflick.txt" 2>/dev/null || { echo "FXFLICK: 0 passed, 1 failed (steps did not finish)"; tail -5 "$OUT/csdbar.log"; exit 1; }
python3 -I tools/fxflick/judge.py "$OUT"
