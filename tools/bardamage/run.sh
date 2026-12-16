#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/bardamage/run.sh -- W-BARDAMAGE: PARTIAL TASK BAR PASS == FULL PASS, PIXEL BY PIXEL.
#
#   bash /root/jarvis/bin/heavy bash tools/bardamage/run.sh [ok|mutant|all]
#
# One machine (tools/design/eh6.sh, KVM) with `damage_check=1` in the taskbar config: the pointer hovers and presses
# pins / start / tray while a launch animation runs (scenario.txt); after every partial pass the taskbar paints the whole
# bar again and prints the pixel difference. check.py wants >= 8 checks and no difference.
#   mutant = `damage_check=3` (COUNTER-PROOF: partial passes do not clear their span, must show differences;
#            `damage_check=2` skips the overlay nodes and differs only while an overlay is on screen)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
MODE=${1:-all}
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
PINS="explorer,settings,taskmgr,edit"
run_one() { # <tag> <damage_check value> <check mode>
    local tag=$1 val=$2 cm=$3
    DESIGNBUILD="$TMPD/build" bash tools/design/eh6.sh "$TMPD/$tag" res=1280x800 uiscale=1 accel=kvm tafel=nein \
        pins="$PINS" tbextra="align=center;labels=never;height=48;clock_lines=2;tray_chevron=1;damage_check=$val" \
        drehbuch="$ROOT/tools/bardamage/scenario.txt" > "$TMPD/$tag.log" 2>&1
    [ -n "${BARDAMAGE_OUT:-}" ] && { mkdir -p "$BARDAMAGE_OUT/$tag"; cp "$TMPD/$tag/serial.txt" "$TMPD/$tag.log" "$BARDAMAGE_OUT/$tag/" 2>/dev/null; }
    python3 tools/bardamage/check.py "$TMPD/$tag/serial.txt" "$cm"
}
rc=0
if [ "$MODE" = ok ] || [ "$MODE" = all ]; then
    echo "== partial pass vs full pass"; run_one ok 1 ok || rc=1
fi
if [ "$MODE" = mutant ] || [ "$MODE" = all ]; then
    echo "== counter-proof: partial pass without the frame repaint"; run_one mutant 3 mutant || rc=1
fi
echo "BARDAMAGE: rc=$rc"
exit $rc
