#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: Firefox's toolbar keeps painting and its menu opens in fullscreen and after leaving it.
#
#   /root/jarvis/bin/heavy bash tools/linuxapps/fxfull.sh <prepared firefox workdir> <outdir>
#
# The workdir comes from tools/linuxapps/prep-firefox.sh and is only read.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin fxfull
trap 'summary_guard; summary_exit_status || exit 1' EXIT
WD=${1:?workdir}
OUT=${2:?outdir}
mkdir -p "$OUT"
. tools/lib/firnenv.sh
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$OUT/asuid" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/asuid.c || exit 1
FIREFOX=/usr/lib/firefox
GUI=1 DONE="FXFULL done" TMO=${TMO:-900} MEM=${MEM:-3072} BLOCKS=${BLOCKS:-1000000} \
    EXTRA="/etc/fx3.sh=$PWD/tools/linuxapps/guest-fxmenu.sh@755 /bin/asuid=$OUT/asuid@755 $FIREFOX/fxfull.cfg=$PWD/tools/linuxapps/fxfull.cfg@644 $FIREFOX/defaults/pref/autoconfig.js=$PWD/tools/linuxapps/fxfull-autoconfig.js@644" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" tools/linuxapps/guest-fxfull-boot.sh "$OUT" > "$OUT/run.log" 2>&1

pass=0; fail=0
check() { # <text> <command...>
    local text=$1; shift
    if "$@"; then pass=$((pass + 1)); echo "PASS  fxfull: $text"; else fail=$((fail + 1)); echo "FAIL  fxfull: $text"; fi
}
line() { grep -ao "FXFULL $1 frames=.*" "$OUT/ser.clean" | tail -1; }
field() { sed -nE "s/.* $2=([^ ]+).*/\1/p" <<< "$(line "$1")"; }
paints() { [ "$(field "$1" frames)" -gt 0 ] 2>/dev/null; }
is() { [ "$(field "$1" "$2")" = "$3" ]; }
differs() { [ -n "$(field "$1" size)" ] && [ "$(field "$1" size)" != "$(field "$2" size)" ]; }

grep -ao 'FXFULL .*' "$OUT/ser.clean"
check "the toolbar paints in the window" paints window
check "fullscreen is granted" is fullscreen full 1
check "fullscreen gives the window another size" differs fullscreen window
check "the toolbar paints in fullscreen" paints fullscreen
check "the menu opens in fullscreen" is fullscreen-menu menu open
check "leaving gives the window its size back" is left size "$(field window size)"
check "the toolbar paints after leaving" paints left
check "the menu opens after leaving" is left-menu menu open
summary_emit "$pass" "$fail" 8
