#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `deskapps`: LibreOffice Writer and GridCraft start on the desktop, draw, save a document through their
# file dialog and leave it on disk. usage: gate.sh [outdir]
#
# DESKAPPS_WD=<dir>   keep and reuse the prepared guest root (default: a temporary one)
set -uo pipefail
cd "$(dirname "$0")/../../.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
OUT=${1:-$T/out}
WD=${DESKAPPS_WD:-$T/wd}
pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
die() { bad "$1"; tail -5 "$2" | sed 's/^/        /'; echo "DESKAPPS: $pass ok, $fail fail"; exit 1; }

if [ ! -f "$WD/run/spec.txt" ]; then
    deb=$(python3 -I tools/linuxapps/lxstore/fetchapp.py gridcraft) || die "GridCraft download" /dev/null
    bash tools/linuxapps/deskapps/prep.sh "$WD" "$deb" > "$T/prep.log" 2>&1 || die "guest root" "$T/prep.log"
fi
GUIAPPS_CONF=tools/linuxapps/deskapps/probe.conf GUIAPPS_STEPS="$PWD/tools/linuxapps/deskapps/steps" \
    GUIAPPS_EXPECT=/dev/null GUIAPPS_MARKERCAP=900 INODES=${INODES:-80000} MEM=${MEM:-4096} \
    bash tools/linuxapps/guiapps-gate.sh "$WD" "$OUT" > "$T/gui.log" 2>&1 && ok "both apps open a window and draw" \
    || bad "window or drawing: $(grep -a '^  FAIL' "$T/gui.log" | tr '\n' ' ')"
ser=$OUT/run/ser.clean
grep -qa '^GUIAPP files writer: .*probe1\.odt' "$ser" && ok "Writer saved an odt through its dialog" || bad "no odt after Writer's save dialog"
grep -qa '^GUIAPP files gridcraft: .*probe-gridcraft' "$ser" && ok "GridCraft saved through the OrientOS file dialog" \
    || bad "no file after GridCraft's save dialog"
echo "DESKAPPS: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
