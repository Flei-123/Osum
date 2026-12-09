#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/startlogo/capture.sh <outdir> -- boot the icon-only taskbar at scale 1, 2, 3 and a 60 px bar
# (the 150 % case: a bar height that is no whole multiple) and keep ppm + serial.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
OUT=${1:?usage: capture.sh <outdir>}
mkdir -p "$OUT"
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
HEAVY=/root/jarvis/bin/heavy
export DESIGNBUILD="${SL_BUILD:-$TMPD/build}"
export OSUM_RTC="base=2026-10-11T11:00:00,clock=vm"
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify"
SCENE="$ROOT/tools/startlogo/scene.txt"
$HEAVY bash tools/design/eh6.sh "$TMPD/o0" res=1280x800 accel=kvm nurbau=ja progs="$PROGS" > "$TMPD/build.log" 2>&1 \
    || { echo "build failed"; tail -5 "$TMPD/build.log"; exit 1; }
run_one() {  # name res scale extra-taskbar-conf
    $HEAVY bash tools/design/eh6.sh "$TMPD/$1" res=$2 accel=kvm uiscale=$3 tafel=nein progs="$PROGS" \
        drehbuch="$SCENE" tbextra="labels=never;align=center${4:-}" > "$TMPD/$1.log" 2>&1
    mkdir -p "$OUT/$1"; cp "$TMPD/$1"/*.ppm "$TMPD/$1/serial.txt" "$OUT/$1/" 2>/dev/null
}
run_one s1 1280x800 1 &
run_one s2 1920x1080 2 &
run_one s3 2496x1664 3 &
run_one s15 1920x1080 1 ";height=48" &
wait
ls "$OUT"/*
