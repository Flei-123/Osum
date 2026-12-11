#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/powermenu/run.sh -- the start menu power popup stands on the power button at UI scale 1, 1.5 and 2.
#
#   /root/jarvis/bin/heavy bash tools/powermenu/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
for scale in 1 1.5 2; do
    out="$TMPD/s$scale"
    args=("uiscale=$scale")
    # uiscale= only takes whole numbers; 150 percent comes from the monitor size in the EDID (like tools/fracscale)
    [ "$scale" = 1.5 ] && args=("uiscale=1" "extra=edid=$(python3 -I tools/fracscale/edid.py 293 165)")
    DESIGNBUILD="$TMPD/build" bash tools/design/eh6.sh "$out" res=1920x1080 accel=kvm mode=light lang=de tafel=nein \
        "${args[@]}" drehbuch="$(pwd)/tools/powermenu/scene.txt" > "$out.log" 2>&1
    if msg=$(python3 -I tools/powermenu/check.py "$out/serial.txt"); then
        pass=$((pass+1)); printf '  OK    scale %s: %s\n' "$scale" "$msg"
    else
        fail=$((fail+1)); printf '  FAIL  scale %s: %s\n' "$scale" "$(echo "$msg" | tr '\n' ' ')"
    fi
done
echo "powermenu: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
