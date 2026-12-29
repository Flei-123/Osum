#!/usr/bin/env bash
# usage: shot.sh <outdir> [badscan]    env: OSK_SCALE=100|125|150|200 (default 100), OSK_SCENE=<script> (default scene.txt)
# Fractional scales come from the monitor size in the EDID (uiscale= takes whole numbers only, see tools/fracscale).
set -uo pipefail
cd "$(dirname "$0")/../.."
OUTD=$1
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify osk osktest"
SCENE=${OSK_SCENE:-"$(dirname "$0")/scene.txt"}
RES=1280x800; EDID_WORD=""
case "${OSK_SCALE:-100}" in
    100) ;;
    125) RES=1920x1080; EDID_WORD="edid=$(python3 -I tools/fracscale/edid.py 390 219)" ;;
    150) RES=1920x1080; EDID_WORD="edid=$(python3 -I tools/fracscale/edid.py 293 165)" ;;
    200) RES=1920x1080; EDID_WORD="edid=$(python3 -I tools/fracscale/edid.py 250 140)" ;;
    *) echo "unknown OSK_SCALE ${OSK_SCALE}"; exit 2 ;;
esac
# osktest runs from boot (not from a terminal): a Ring-3 terminal keeps the program's stdout away from the serial line the judge reads.
WIGAPP="wigapp=/bin/osktest"
[ "${2:-}" = badscan ] && WIGAPP="$WIGAPP,badscan"
O="$TMPD/o"
bash tools/design/eh6.sh "$O" res=$RES accel=kvm ton=ja mode=light progs="$PROGS" lang=en tafel=nein drehbuch="$SCENE" "extra=$WIGAPP $EDID_WORD keylog" > "$TMPD/o.log" 2>&1 < /dev/null
mkdir -p "$OUTD"; cp "$O"/*.ppm "$O/serial.txt" "$O/fahren.log" "$OUTD/" 2>/dev/null
ls "$OUTD" | tr '\n' ' '; tail -3 "$TMPD/o.log"
