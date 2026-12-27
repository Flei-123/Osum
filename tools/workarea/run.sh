#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/workarea/run.sh -- a window opens inside what the taskbar leaves free, also one that asks for more than that.
#
#   /root/jarvis/bin/heavy bash tools/workarea/run.sh
#
# 1920x1080 at 150 % (the HP, 27.12.2026): Settings asks for 700 points of height, 720 are there and the floating taskbar needs
# its share. The window server's own list (F12) gives the rectangles. KEEP=<dir> keeps the screenshots.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="$(pwd)/lib"
. tools/lib/summary.sh
summary_begin WORKAREA
if [ -n "${KEEP:-}" ]; then OUT=$KEEP; mkdir -p "$OUT"; trap summary_guard EXIT
else OUT=$(mktemp -d); trap 'summary_guard; rm -rf "$OUT"' EXIT; fi
SCREEN_W=1920
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

echo "== sources =="
hits=$(grep -rnE '(FIT_TASKBAR|POPUP_BOTTOM_RESERVE)' --include=*.fi kernel)
[ -z "$hits" ] && ok "no program guesses the height of the taskbar for Wayland windows" || bad "guessed taskbar height: $hits"
# decodemo shows a frame being taken off on purpose
hits=$(grep -rnE 'WS_DECO, 0\)' --include=*.fi --exclude=decodemo.fi kernel/user)
[ -z "$hits" ] && ok "frameless windows are opened with WO_FRAMELESS, not stripped of a frame afterwards" || bad "frame taken off after opening: $hits"

cat > "$OUT/script.txt" <<'DREH'
warteauf desktop: image || 200
warte 20
foto settings
taste f12
warte 2
DREH
edid=$(python3 -I tools/fracscale/edid.py 293 165)
bash tools/design/eh6.sh "$OUT/run" accel=kvm res=${SCREEN_W}x1080 lang=de halt=400 tafel=nein mode=dark \
    progs="desktop taskbar settings explorer launcher sh" xfile=/etc/wallpaper=assets/wallpapers/lake.jpg drehbuch="$OUT/script.txt" \
    extra="edid=$edid nostart wigapp=/bin/settings" > "$OUT/run.log" 2>&1
S="$OUT/run/serial.txt"
[ -s "$S" ] || { echo "FAILED: no serial output"; tail -20 "$OUT/run.log"; exit 1; }

echo "== Settings at 150 % =="
# layer 1 = app windows, layer 2 = the taskbar
win=$(sed -nE 's/.*wm: fen .* x=([0-9]+) y=([0-9]+) w=([0-9]+) h=([0-9]+) lay=1 .*/\1 \2 \3 \4/p' "$S" | tail -1)
bar=$(sed -nE 's/.*wm: fen .* y=([0-9]+) w=[0-9]+ h=[0-9]+ lay=2 .*/\1/p' "$S" | tail -1)
read -r x y w h <<< "$win"
if [ -n "$win" ] && [ -n "$bar" ]; then
    [ $((y + h)) -le "$bar" ] && ok "it ends above the taskbar ($((y + h)) <= $bar)" || bad "it ends at $((y + h)), the taskbar begins at $bar"
    [ $((x + w)) -le "$SCREEN_W" ] && ok "it ends on the screen ($((x + w)))" || bad "it ends at $((x + w)) of $SCREEN_W"
else
    bad "no window list: window '$win', taskbar '$bar'"
fi
total=$(grep -ac 'fuiapp: canvas w=' "$S")
unshared=$(grep -a 'fuiapp: canvas w=' "$S" | grep -v 'atomic=1')
[ "$total" -ge 2 ] && [ -z "$unshared" ] && ok "all $total windows kept their shared picture (only changed rows are repainted)" \
    || bad "windows without a shared picture (of $total): $unshared"
summary_emit "$pass" "$fail"
