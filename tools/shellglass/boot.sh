#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# One guest boot with the shell's surfaces photographed. usage: boot.sh <tree> <outdir> <script> [eh6 key=value ...]
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
tree=${1:?tree} out=${2:?outdir} script=${3:?script}
shift 3
PROGS="desktop taskbar settings launcher explorer term sh echo ls cat cp ps uname date df mkdir rm mv grep head tail wc true false sleep kill sort uniq theme"
mkdir -p "$out"
out=$(cd "$out" && pwd)
# the two stylesheets switch.txt puts in place
extra=(xfile="/etc/foreign.fss=$HERE/foreign.fss" xfile="/etc/broken.fss=$HERE/broken.fss")
# theme.conf as the theme book would rewrite it (the guest shell cannot redirect); this boot has no /proc for `theme`
mode=dark
for a in "$@"; do case "$a" in mode=*) mode=${a#*=} ;; esac; done
for stamp in 7 8; do
    printf 'scheme=day\ndark_scheme=midnight\nmode=%s\nshape=osum\nshadow=off\nstyle=%s\n' "$mode" "$stamp" > "$out/conf$stamp"
    extra+=(xfile="/etc/conf$stamp=$out/conf$stamp")
done
cd "$tree" && DESIGNBUILD="${DESIGNBUILD:-$out/build}" bash tools/design/eh6.sh "$out" res=1280x800 accel=kvm tafel=nein \
    pins=terminal,explorer progs="$PROGS" "${extra[@]}" \
    drehbuch="$script" "$@" > "$out/boot.log" 2>&1
