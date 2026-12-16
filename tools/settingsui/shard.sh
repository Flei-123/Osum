#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingsui/shard.sh -- one guest that walks a subset of the Settings pages (called by run.sh, one heavy slot each).
#
#   bash tools/settingsui/shard.sh <outdir> <halt-seconds> <first|more> <pages> [audit args...]
#
# "first" shards also open the search field with a query that matches nothing; "more" shards skip it.
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=$1; GUEST_HALT=$2; ROLE=$3; PAGES=$4
shift 4
# the start button sits 20 px above the bottom edge of the screen (default 1280x800)
YRES=800
for a in "$@"; do case "$a" in res=*) r=${a#res=}; YRES=${r#*x} ;; esac; done
DREH="$OUT-drehbuch.txt"
{
  echo "warte 12"
  echo "klick 24,$((YRES-20))"; echo "warte 3"
  echo "klickauf start_Settings"; echo "warte 12"
  echo "foto 00-start"
  for p in $PAGES; do
    python3 -I tools/settingsnav/steps.py "$p"; echo "foto page-$p"
  done
  if [ "$ROLE" = first ]; then
    echo "taste ctrl-f"; echo "tippe zzzz"; echo "warte 2"; echo "foto search-empty"
  fi
} > "$DREH"
AUDIT_STOP_AFTER_DRIVE=1 DESIGNBUILD="$OUT-build" \
  bash tools/design/audit.sh "$OUT" accel=kvm uitrace=yes halt="$GUEST_HALT" drehbuch="$DREH" "$@" > "$OUT.log" 2>&1
rc=$?
rm -rf "$OUT-build" "$DREH"
exit $rc
