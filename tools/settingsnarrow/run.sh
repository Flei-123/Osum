#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingsnarrow/run.sh -- Z1: Settings in a narrow / low window (list -> page navigation, scrolling pages).
#
#   /root/jarvis/bin/heavy bash tools/settingsnarrow/run.sh [<outdir>] [cfg ...]     cfg = nav1 | nav2 | low | mut-<cfg> (default: nav1 nav2 low mut-nav2 mut-low)
#
#   nav1  640x480, scale 1 -> window 600 wide: navigation mode (list, page with Back)
#   nav2  1280x800, scale 2 -> 640x400 points: navigation mode, low
#   low   800x480, scale 1 -> two-column squeeze + scrolling page area (no navigation mode)
#   mut-<cfg>  the same run with a settings build whose panes measure only their box (the old content height):
#              the "last control inside the window at the end" check must turn red there
#
# `rad -N` = N notches DOWN (the guest sees wheel up for a positive QEMU dz).
# Per boot (tools/design/audit.sh): open Settings, wheel over the list (to the end, then 3 notches back), open "Updates" (nav) / "Netz" (low), wheel over the page, Back.
# The window reports `settings: layout nav= detail= scroll= content= view= off=` (content/view/off of the page or list area,
# pixels) after every change; tools/settingsnarrow/check.py reads them and the pictures.
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
shift || true
CFGS=${*:-nav1 nav2 low mut-nav2 mut-low}
mkdir -p "$OUT"
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh

# Prebuilt settings.elf in the design build dir: audit.sh keeps it because it is newer than every source.
build_box_only_settings() {
  local dest=$1 src
  src=$(mktemp -d)
  cp -a kernel/user "$src/user"
  python3 -I - "$src/user/fuiscene/fsctl.fi" <<'PY' || { rm -rf "$src"; return 1; }
import sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
deep = "        ch = pane_content_h(cn)\n"
if deep not in text:
    sys.exit("box-only mutant anchor missing")
open(path, "w", encoding="utf-8").write(text.replace(deep, ""))
PY
  "$FIRNC" -c "$src/user/settings.fi" -o "$src/settings.o" > "$src/cc.log" 2>&1 \
    && ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$dest/settings.elf" "$src/settings.o" \
    && strip --strip-all "$dest/settings.elf"
  local rc=$?
  [ $rc = 0 ] || head -5 "$src/cc.log"
  rm -rf "$src"
  return $rc
}
total_fail=0
for cfg in $CFGS; do
  case "${cfg#mut-}" in
    nav1) RES=640x480;  EXTRA="" ;;
    nav2) RES=1280x800; EXTRA="uiscale=2" ;;
    low)  RES=800x480;  EXTRA="" ;;
    *) echo "unknown cfg $cfg"; exit 2 ;;
  esac
  D="$OUT/$cfg"
  mkdir -p "$D"
  YRES=${RES#*x}
  XRES=${RES%x*}
  DREH="$D-drehbuch.txt"
  {
    echo "warte 12"
    echo "klick 24,$((YRES-20))"; echo "warte 3"
    echo "klickauf start_Settings"; echo "warte 12"
    echo "foto 00-start"
    echo "fahre $((XRES/2)),$((YRES/2))"; echo "warte 1"
    echo "rad -6"; echo "warte 2"; echo "foto 01-wheel1"
    echo "rad -10"; echo "warte 2"; echo "foto 02-wheel2"
    case "${cfg#mut-}" in
      nav*) SETTINGSNAV_POINT="$((XRES/2)),$((YRES/2))" python3 -I tools/settingsnav/steps.py 16 ;;
      *) echo "rad 3"; echo "warte 2"; echo "klickauf srecttabd" ;;
    esac
    echo "warte 3"; echo "foto 03-page"
    # the page wheel goes over the page margin: a list box under the pointer (Colour scheme) would take the notches itself
    case "${cfg#mut-}" in nav*) PGX=$((XRES/45)) ;; *) PGX=$((XRES/2)) ;; esac
    echo "fahre $PGX,$((YRES/2))"; echo "warte 1"
    echo "rad -8"; echo "warte 2"; echo "foto 04-page-wheel1"
    echo "rad -8"; echo "warte 2"; echo "foto 05-page-wheel2"
    # to the end with the pointer in the middle (over an inner table on most pages): the table hands the wheel to the page
    echo "fahre $((XRES/2)),$((YRES/2))"; echo "warte 1"
    echo "rad -40"; echo "warte 3"; echo "foto 08-page-end"
    echo "rad 40"; echo "warte 6"
    for _k in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do echo "taste tab"; echo "warte 0.6"; done
    echo "warte 2"; echo "foto 07-focus"
    case "${cfg#mut-}" in nav*) echo "klickauf srectwhp" ;; esac
    echo "warte 3"; echo "foto 06-back"
  } > "$DREH"
  export DESIGNBUILD="${DESIGNBUILD:-$D-build}"
  if [ "$cfg" != "${cfg#mut-}" ]; then
    mkdir -p "$DESIGNBUILD"
    if ! build_box_only_settings "$DESIGNBUILD"; then
      echo "== $cfg: box-only mutant does not build"; total_fail=$((total_fail+1))
      rm -rf "$DESIGNBUILD" "$DREH"; unset DESIGNBUILD; continue
    fi
  fi
  # shellcheck disable=SC2086
  bash tools/design/audit.sh "$D" accel=kvm uitrace=yes halt=420 res=$RES $EXTRA drehbuch="$DREH" > "$D.log" 2>&1
  echo "== $cfg ($RES $EXTRA)"
  python3 -I tools/settingsnarrow/check.py "$cfg" "$D/serial.txt" "$D" || total_fail=$((total_fail+1))
  rm -rf "$D-build" "$DREH"
  unset DESIGNBUILD
done
echo "SETTINGSNARROW: $total_fail config(s) failed"
[ "$total_fail" = 0 ]
