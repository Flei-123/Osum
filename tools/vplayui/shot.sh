#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# One booted walk through the player: shot.sh <outdir> <clip|folder> <drehbuch> [mode] [uiscale]
# A clip is offered as zz.mov; a folder is copied file by file.
set -uo pipefail
cd "$(dirname "$0")/../.."
OUTD=$1
CLIP=$2
SCENE=$3
MODE=${4:-light}
UISCALE=${5:-1}
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify orientbus act mediad viewer"
O="$TMPD/o"
FILES=()
if [ -d "$CLIP" ]; then
    for f in "$CLIP"/*; do FILES+=("xfile=/data/${f##*/}=$f" "xfile=/users/tester/${f##*/}=$f"); done
else
    FILES=("xfile=/data/zz.mov=$CLIP" "xfile=/users/tester/zz.mov=$CLIP")
fi
# usb=nein: the media key has to reach the PS/2 keyboard, the emulated USB one has none.
bash tools/design/eh6.sh "$O" res=1280x800 accel=kvm ton=ja usb=nein mode="$MODE" progs="$PROGS" lang=en tafel=nein uiscale="$UISCALE" "${FILES[@]}" drehbuch="$SCENE" > "$TMPD/o.log" 2>&1 < /dev/null
mkdir -p "$OUTD"; cp "$O"/*.ppm "$O/serial.txt" "$O/fahren.log" "$OUTD/" 2>/dev/null
cp "$TMPD/o.log" "$OUTD/build.log"
