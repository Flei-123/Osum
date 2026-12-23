#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# One booted walk through the player: shot.sh <outdir> <clip> <drehbuch> [mode] [uiscale]
set -uo pipefail
cd "$(dirname "$0")/../.."
OUTD=$1
CLIP=$2
SCENE=$3
MODE=${4:-light}
UISCALE=${5:-1}
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify orientbus act mediad vplay"
O="$TMPD/o"
# usb=nein: the media key has to reach the PS/2 keyboard, the emulated USB one has none.
bash tools/design/eh6.sh "$O" res=1280x800 accel=kvm ton=ja usb=nein mode="$MODE" progs="$PROGS" lang=en tafel=nein uiscale="$UISCALE" xfile="/data/zz.mov=$CLIP" xfile="/users/tester/zz.mov=$CLIP" drehbuch="$SCENE" > "$TMPD/o.log" 2>&1 < /dev/null
mkdir -p "$OUTD"; cp "$O"/*.ppm "$O/serial.txt" "$O/fahren.log" "$OUTD/" 2>/dev/null
cp "$TMPD/o.log" "$OUTD/build.log"
