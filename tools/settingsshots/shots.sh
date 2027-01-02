#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingsshots/shots.sh -- pictures of the main Settings pages for before/after layout reviews.
#
#   /root/jarvis/bin/heavy bash tools/settingsshots/shots.sh <outdir> <scale 1|2> <light|dark> [page ...]
#
# One boot (tools/design/audit.sh), one picture per page (page numbers: kernel/user/settings.d/settings.pagemap).
# SHOTS_LANG=de renders the German interface (default en).
# Pictures land in <outdir>/run/*.png. No verdict: the run only fails when the boot or a page navigation fails.
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:?usage: shots.sh <outdir> <scale> <light|dark> [page ...]}
SCALE=${2:-1}
MODE=${3:-light}
shift 3 || true
PAGES=${*:-0 1 3 11 15}
mkdir -p "$OUT/run"
RES="1280x800"
START_XY="24,780"
if [ "$SCALE" = "2" ]; then
  RES="1920x1080"
  START_XY="48,1050"
fi
DARK_ARG=""
if [ "$MODE" = "dark" ]; then
  DARK_ARG="dark_scheme=midnight"
fi
# The start menu rectangle is named after the localized app title.
SETTINGS_NAME=Settings
[ "${SHOTS_LANG:-en}" = "de" ] && SETTINGS_NAME=Einstellungen
DREH="$OUT/drehbuch.txt"
{
  echo "warte 12"
  echo "klick $START_XY"; echo "warte 3"
  echo "klickauf start_$SETTINGS_NAME"; echo "warte 12"
  echo "warteauf settings: nav route=settings://personalization page=0 || 90"
  for p in $PAGES; do
    python3 -I tools/settingsnav/steps.py "$p"
    echo "warte 3"; echo "foto page$p"
  done
} > "$DREH"
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
bash tools/design/audit.sh "$OUT/run" accel=kvm uitrace=yes halt="${SHOTS_HALT:-420}" res="$RES" mode="$MODE" lang="${SHOTS_LANG:-en}" $DARK_ARG uiscale="$SCALE" drehbuch="$DREH" > "$OUT/audit.log" 2>&1
rc=$?
rm -rf "$OUT/build" "$DREH"
ls "$OUT/run"/*.png 2>/dev/null | wc -l
exit $rc
