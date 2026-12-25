#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Terminal zoom + title-bar tabs gate (README.md). Run 1: the real script (Ctrl+Plus/Minus/0, Ctrl+wheel). Run 2, the
# counter-proof: the server refuses the strip (kernel word `nostrip`) and the script sends the keys WITHOUT Ctrl, so
# nothing zooms and the tabs stay a row under the title bar; the same checks must fail there.
#   ZOOM_KEEP=<dir> keeps serial + pictures, ZOOM_SHOTS=1 refreshes docs/shots/termr3/z*.png
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin TERMZOOM
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"; summary_guard' EXIT
export DESIGNBUILD="$TMPD/build"
: > "$TMPD/flag"
run_case() { # <name> <script> [machine args...]
    local name=$1 script=$2; shift 2
    bash tools/design/eh6.sh "$TMPD/$name" accel=kvm tafel=nein moreprogs=term "xfile=/etc/termdump=$TMPD/flag" \
        drehbuch="$script" "$@" > "$TMPD/$name.log" 2>&1
}
run_case run tools/termr3/zoom.txt
python3 tools/termr3/zoom.py "$TMPD/run" > "$TMPD/new.txt"
cat "$TMPD/new.txt"
[ -n "${ZOOM_SKIP_OLD:-}" ] || run_case old tools/termr3/zoomold.txt extra=nostrip
[ -d "$TMPD/old" ] && python3 tools/termr3/zoom.py "$TMPD/old" > "$TMPD/old.txt" || : > "$TMPD/old.txt"
fails_old=$(grep -c '^  FAIL' "$TMPD/old.txt")
fails_new=$(grep -c '^  FAIL' "$TMPD/new.txt")
oks_new=$(grep -c '^  OK' "$TMPD/new.txt")
echo "== counter-proof: old behaviour (no zoom keys, strip under the title bar) =="
summary_quote "$TMPD/old.txt"
[ -n "${ZOOM_KEEP:-}" ] && { mkdir -p "$ZOOM_KEEP"; cp -r "$TMPD/run" "$ZOOM_KEEP/new"; cp -r "$TMPD/old" "$ZOOM_KEEP/old"; }
if [ -n "${ZOOM_SHOTS:-}" ]; then
    mkdir -p docs/shots/termr3
    for n in "$TMPD"/run/z*.ppm; do python3 tools/design/ppm2png.py "$n" "docs/shots/termr3/$(basename "$n" .ppm).png" > /dev/null 2>&1; done
fi
echo "== result =="
pass=$oks_new; fail=$fails_new
if [ "$fails_old" -ge 6 ]; then
    echo "  OK    in the old state $fails_old checks fail: they measure something"
else
    echo "  FAIL  in the old state only $fails_old checks fail"; fail=$((fail+1))
fi
summary_emit "$pass" "$fail" 12
summary_exit_status
