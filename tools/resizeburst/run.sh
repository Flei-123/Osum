#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/resizeburst/run.sh -- r1787 gate: edge-drag resize is coalesced to at most one apply per 16 ms.
#
#   bash tools/resizeburst/run.sh
#
# One QEMU desktop boot (tools/design/audit.sh): four back-to-back 1-pixel pointer bursts (right, bottom, left, top edge) on
# the Settings window. Counters from `wm: gezogen` (kernel/ui/wm/wminput.fi): req = targets queued, app = resizes applied
# (wmresize.apply_frame, under the compose lock; coalescing needs moves < 16 ms apart, HMP is slower), unl = applies that had to run without the lock.
# Before the fix every pointer move resized the window on the input CPU (req == app, a `wm: zieh k=` serial line each).
# Counter-proof: run this script on an old main -- it must fail (zieh lines present, no counters).
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
AUDIT_STOP_AFTER_DRIVE=1 AUDIT_TIMEOUT=900 bash tools/design/audit.sh "$TMPD/run" accel=kvm uitrace=yes halt=600 res=1280x800 uiscale=1 \
    drehbuch="${RESIZEBURST_SCRIPT:-tools/resizeburst/script.txt}" > "$TMPD/run.log" 2>&1
[ -s "$TMPD/run/serial.txt" ] || { echo "  FAIL  no serial output: $(tail -n 3 "$TMPD/run.log" | tr '\n' ' ')"; exit 1; }
if [ -n "${KEEP:-}" ]; then mkdir -p "$KEEP"; cp "$TMPD/run/serial.txt" "$TMPD/run.log" "$KEEP/"; fi
python3 -I tools/resizeburst/check.py "$TMPD/run/serial.txt"
