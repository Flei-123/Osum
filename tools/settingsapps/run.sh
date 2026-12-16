#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingsapps/run.sh -- package settings live under Settings > Apps > <app> (mounted routes), QEMU click test.
#
#   /root/jarvis/bin/heavy bash tools/settingsapps/run.sh [<outdir>] [old=<tree of the old main>]
#
# Boot A (xremote bundle in /apps): Apps page lists "Remote control", a click opens it (route settings://apps/xremote,
# 3 crumbs), Back returns to Apps, a second `settings target=settings://apps/xremote` (the package start) opens it directly.
# Boot B (no package): the Apps page has no such entry. check.py judges the serial logs and proves itself red on doctored logs.
# old=<tree>: the same boot A on the old main must NOT reach the route (counter-proof).
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
OUT=""; OLD=""
for a in "$@"; do case "$a" in old=*) OLD=${a#old=} ;; *) OUT=$a ;; esac; done
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
APPS_PAGE=18
PKG_DIR=/apps/xremote.osp
PKG_FILES="/apps/ $PKG_DIR/ $PKG_DIR/INFO=pakete/xremote/INFO@0644 $PKG_DIR/SETTINGS=pakete/xremote/SETTINGS@0644 $PKG_DIR/start=pakete/xremote/start@0755"

script() {
  local with_pkg=$1
  echo "warteauf taskbar: start x= || 420"; echo "warte 8"
  echo "klick 24,780"; echo "warte 3"
  echo "klickauf start_Settings"; echo "warte 12"
  echo "warteauf settings: nav route=settings://personalization page=0 || 150"
  echo "marke settings: nav route=settings://apps page=$APPS_PAGE"
  python3 -I tools/settingsnav/steps.py $APPS_PAGE
  echo "warteneu settings: nav route=settings://apps page=$APPS_PAGE || 90"; echo "warte 3"
  echo "foto 01-apps"
  [ "$with_pkg" = 1 ] || { echo "monitor quit"; return; }
  echo "marke settings: nav route=settings://apps/xremote"
  echo "klickauf srectptaba"; echo "warteneu settings: nav route=settings://apps/xremote || 60"
  echo "warte 3"; echo "foto 02-page"
  echo "marke settings: nav route=settings://apps page=$APPS_PAGE"
  echo "klickauf srectnavback"; echo "warteneu settings: nav route=settings://apps page=$APPS_PAGE || 60"
  echo "warte 2"; echo "foto 03-back"
  echo "marke settings: nav route=settings://apps/xremote"
  echo "klick 24,780"; echo "warte 3"
  echo "klickauf start_Remote control"; echo "warteneu settings: nav route=settings://apps/xremote || 90"
  echo "warte 3"; echo "foto 04-deeplink"
  echo "monitor quit"
}

boot() {
  local name=$1 with_pkg=$2 tree=$3 extra=""
  local d="$OUT/$name"; mkdir -p "$d"
  if [ "$with_pkg" = 1 ]; then
    printf 'xremote net\n' > "$d/apprights.conf"
    extra="$PKG_FILES /etc/apprights.conf=$d/apprights.conf@0644"
  fi
  script "$with_pkg" > "$d/drehbuch.txt"
  (cd "$tree" && DESIGNBUILD="$d/build" AUDIT_PROC=1 AUDIT_TIMEOUT=${AUDIT_TIMEOUT:-1700} AUDIT_MKFS_EXTRA="$extra" \
    bash tools/design/audit.sh "$d/run" accel=kvm uitrace=yes fs=an res=1280x800 progs="desktop taskbar settings launcher explorer edit sh echo ls cat theme apprights" halt=${SA_HALT:-1500} drehbuch="$d/drehbuch.txt" > "$d/audit.log" 2>&1)
  rm -rf "$d/build"
}

for step in ${SA_BOOTS:-with without old}; do
  case "$step" in
    with) boot with 1 "$ROOT" ;;
    without) boot without 0 "$ROOT" ;;
    old) [ -n "$OLD" ] && boot old 1 "$OLD" ;;
  esac
done
python3 -I tools/settingsapps/check.py "$OUT" ${OLD:+old}
