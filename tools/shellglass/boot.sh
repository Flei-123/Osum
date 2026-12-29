#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# One guest boot with the shell's surfaces photographed. usage: boot.sh <tree> <outdir> <script> [eh6 key=value ...]
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
tree=${1:?tree} out=${2:?outdir} script=${3:?script}
shift 3
tree_abs=$(cd "$tree" && pwd)
PROGS="desktop taskbar settings launcher explorer term sh echo ls cat cp ps uname date df mkdir rm mv grep head tail wc true false sleep kill sort uniq theme"
mkdir -p "$out"
out=$(cd "$out" && pwd)
# two themes of the device that differ in nothing but the stylesheet beside them
extra=()
for pair in crimson:foreign broken:broken; do
    extra+=(xfile="/etc/themes/${pair%:*}.theme=$tree_abs/assets/themes/mitternacht.theme" xfile="/etc/themes/${pair%:*}.fss=$HERE/${pair#*:}.fss")
done
cd "$tree" && DESIGNBUILD="${DESIGNBUILD:-$out/build}" bash tools/design/eh6.sh "$out" res=1280x800 accel=kvm tafel=nein \
    pins=terminal,explorer progs="$PROGS" extra="osum vfs" "${extra[@]}" \
    drehbuch="$script" "$@" > "$out/boot.log" 2>&1
