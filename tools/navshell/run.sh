#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/navshell/run.sh -- Settings shell on the route table (r1455/r1456): sidebar, back/forward/up, breadcrumbs, search by route.
#
#   /root/jarvis/bin/heavy bash tools/navshell/run.sh [<outdir>]
#
# One QEMU boot (tools/design/audit.sh, 1280x800): open Settings, click Themes in the sidebar, Up, Back, Back, Forward, a breadcrumb,
# then type a search word and press Enter. Settings prints `settings: nav route=... page= crumbs= back= fwd= up= depth= side= hits= rawkeys=`
# and the rects navback / navfwd / navcrumb<a..> / tab<a..>. tools/navshell/check.py judges the serial log and the pictures,
# and proves itself red on doctored copies of the log (counter-proof).
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
D="$OUT/run"
mkdir -p "$D"
DREH="$OUT/drehbuch.txt"
{
  echo "warte 12"
  echo "klick 45,749"; echo "warte 3"
  echo "klickauf start_Settings"; echo "warte 12"
  echo "warteauf settings: nav route=settings://personalization page=0 || 90"
  echo "foto 00-start"
  echo "marke settings: nav route=settings://personalization/themes page=7"
  python3 -I tools/settingsnav/steps.py 7; echo "warteneu settings: nav route=settings://personalization/themes page=7 || 30"
  echo "warte 2"; echo "foto 01-themes"
  echo "marke settings: nav route=settings://personalization page=0"
  echo "klickauf srectnavcrumbb"; echo "warteneu settings: nav route=settings://personalization page=0 || 30"
  echo "warte 2"; echo "foto 02-crumb"
  echo "marke settings: nav route=settings://personalization/themes page=7"
  echo "klickauf srectnavback"; echo "warteneu settings: nav route=settings://personalization/themes page=7 || 30"
  echo "warte 2"; echo "foto 03-back"
  echo "marke settings: nav route=settings://personalization page=0"
  echo "klickauf srectnavback"; echo "warteneu settings: nav route=settings://personalization page=0 || 30"
  echo "warte 2"
  echo "marke settings: nav route=settings://personalization/themes page=7"
  python3 -I tools/settingsnav/steps.py 7; echo "warteneu settings: nav route=settings://personalization/themes page=7 || 30"
  echo "warte 2"; echo "foto 04-reopen"
  echo "marke settings: nav route=settings://personalization page=0"
  echo "klickauf srectnavcrumbb"; echo "warteneu settings: nav route=settings://personalization page=0 || 30"
  echo "warte 2"; echo "foto 05-crumb"
  echo "marke settings: nav route=settings://system/display page=1"
  python3 -I tools/settingsnav/steps.py 1; echo "warteneu settings: nav route=settings://system/display page=1 || 30"
  echo "warte 2"; echo "foto 08-display"
  echo "marke settings: nav route="
  python3 -I tools/settingsnav/steps.py 15; echo "warteneu settings: nav route=settings://devices/mouse page=15 || 30"
  echo "warte 2"; echo "foto 10-input"
  echo "marke settings: nav route="
  python3 -I tools/settingsnav/steps.py 11; echo "warteneu settings: nav route=settings://system/advanced page=11 || 30"
  echo "warte 2"
  echo "marke settings: nav route="
  python3 -I tools/settingsnav/steps.py 34; echo "warteneu settings: nav route=settings://system/developer page=34 || 30"
  echo "warte 2"; echo "foto 11-developer"
  echo "klickauf srectwdu"; echo "warte 1"
  echo "marke settings: nav route=settings://system/display-advanced page=19"
  echo "tippe gamma"; echo "warte 3"; echo "taste ret"
  echo "warteneu settings: nav route=settings://system/display-advanced page=19 || 30"
  echo "warte 2"; echo "foto 09-advanced"
  echo "klickauf srectwdu"; echo "warte 1"
  echo "taste ctrl-a"; echo "tippe power"; echo "warte 3"; echo "foto 06-search"
  echo "marke settings: nav route=settings://system/power page=16"
  echo "taste ret"; echo "warteneu settings: nav route=settings://system/power page=16 || 30"
  echo "warte 2"; echo "foto 07-result"
} > "$DREH"
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
bash tools/design/audit.sh "$D" accel=kvm uitrace=yes halt=1200 res=1280x800 drehbuch="$DREH" > "$OUT/audit.log" 2>&1
python3 -I tools/navshell/check.py "$D/serial.txt" "$D"
rc=$?
rm -rf "$OUT/build" "$DREH"
exit $rc
