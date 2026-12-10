#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:?usage: shots.sh <outdir> [scene]}
SCENE=${2:-tools/fonts/shots.txt}
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
HEAVY=/root/jarvis/bin/heavy
export DESIGNBUILD="$TMPD/build"
export OSUM_RTC="base=2026-10-11T11:00:00,clock=vm"
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify"
python3 -I tools/fonts/stage.py tools/fonts/catalog.json assets/fonts "$TMPD/stage" > /dev/null || exit 1
mkdir -p "$OUT"

extra() {
    local out="/lib/fonts/ /lib/fonts/index=$TMPD/stage/lib/fonts/index@0644" id
    for id in inter ibm-plex-sans liberation-sans liberation-mono noto-sans-mono jetbrains-mono; do
        out="$out /lib/fonts/$id/ /lib/fonts/$id/regular.ttf=$TMPD/stage/lib/fonts/$id/regular.ttf@0644 /lib/fonts/$id/bold.ttf=$TMPD/stage/lib/fonts/$id/bold.ttf@0644"
    done
    printf '%s /etc/fonts.conf=%s@0644' "$out" "$1"
}

run_one() {
    local name=$1 scale=$2 sans=$3 mono=$4
    printf 'sans=/lib/fonts/%s/regular.ttf\nbold=/lib/fonts/%s/bold.ttf\nmono=/lib/fonts/%s/regular.ttf\n' "$sans" "$sans" "$mono" > "$TMPD/$name.conf"
    EH_MKFS_EXTRA="$(extra "$TMPD/$name.conf")" $HEAVY bash tools/design/eh6.sh "$TMPD/$name" res=1280x800 accel=kvm uiscale=$scale tafel=nein progs="$PROGS" \
        drehbuch="$PWD/$SCENE" textsmooth=grey > "$TMPD/$name.log" 2>&1
    for f in "$TMPD/$name"/*.ppm; do
        [ -f "$f" ] && python3 tools/design/ppm2png.py "$f" "$OUT/$name-$(basename "${f%.ppm}").png" > /dev/null 2>&1
    done
    tail -2 "$TMPD/$name.log"
}

$HEAVY bash tools/design/eh6.sh "$TMPD/o0" res=1280x800 accel=kvm nurbau=ja progs="$PROGS" > "$TMPD/build.log" 2>&1 || { tail -5 "$TMPD/build.log"; exit 1; }
for scale in 1 2; do
    run_one "s$scale-inter-liberation-mono" $scale inter liberation-mono &
    run_one "s$scale-ibm-plex-sans-jetbrains-mono" $scale ibm-plex-sans jetbrains-mono &
    run_one "s$scale-liberation-sans-noto-sans-mono" $scale liberation-sans noto-sans-mono &
done
wait
ls "$OUT"
