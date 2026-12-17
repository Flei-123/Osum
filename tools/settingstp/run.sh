#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingstp/run.sh -- Settings Touchpad page (W-TPSET4, page 30, keys K_TP_*).
#
#   /root/jarvis/bin/heavy bash tools/settingstp/run.sh [<outdir>]
#
# One boot (tools/design/audit.sh): open Settings, open the Touchpad page (advanced child of Input: tools/settingsnav/steps.py scrolls to its tab), open the five expanders, click tap and the cursor speed slider, close Taps again. QEMU has no touchpad: since the capability gate (tools/settingscaps) every control is greyed with a reason and the clicks must store nothing -- check.py judges that case; on a guest WITH a pad (real hardware) it judges the stores as before. Settings prints `settings: touchpad v0,..,v28 i=<n> ok=<0|1>` after every change
# (table order: tap tap2 drag corner natural scroll momentum pinch speed swipe3 swipe4 typing enabled edge draglock mouseoff sens zone tap3 tap4 sw3l/r/u/d sw4l/r/u/d cursor). check.py judges and proves itself
# red on doctored copies of the log.
set -uo pipefail
cd "$(dirname "$0")/../.."
python3 -I tools/settingstp/boolvalues.py || exit 1
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
D="$OUT/run"
mkdir -p "$D"
DREH="$OUT/drehbuch.txt"
YRES=800
{
  echo "warte 12"
  echo "klick 24,$((YRES-20))"; echo "warte 3"
  echo "klickauf start_Settings"; echo "warte 12"
  echo "warteauf settings: nav route=settings://personalization page=0 || 90"
  python3 -I tools/settingsnav/steps.py 30; echo "warte 3"; echo "foto 01-touchpad"
  # Expanders open bottom-first so the headers above keep their place; the controls of Taps then sit right under its header.
  for X in tpx4 tpx3 tpx2 tpx1; do echo "klickauf srect$X"; echo "warte 3"; done
  echo "foto 02-touchpad-open"
  echo "klickauf srecttptap"; echo "warte 2"
  echo "klickauf srecttpcur"; echo "warte 2"
  echo "klickauf srecttpx0"; echo "warte 3"
  echo "klickauf srecttpx1"; echo "warte 3"; echo "foto 03-touchpad-closed-taps"
} > "$DREH"
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
bash tools/design/audit.sh "$D" accel=kvm uitrace=yes halt=420 drehbuch="$DREH" > "$OUT/audit.log" 2>&1
python3 -I tools/settingstp/check.py "$D/serial.txt" "$D"
rc=$?
rm -rf "$OUT/build" "$DREH"
exit $rc
