#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/sliderhold/run.sh -- a slider that was grabbed follows the pointer until the button is up, wherever the pointer is.
#
# WHAT IT MEASURES (the real settings.elf and paneldemo.elf on the Linux host, scripted pointer of tools/settingspreview):
#   1. Settings, pointer speed: a drag to the right that drifts 90 px above the bar sets a new value on EVERY step.
#      Each step stores the value and rebuilds the page, so this is also the drag that survives a rebuild;
#   2. outside the window on the left (negative position) the slider stops at its minimum, on the right at its maximum;
#   3. a move after the release changes nothing;
#   4. a switch pressed and released somewhere else is not switched, pressed and released on it, it is;
#   5. Quick settings, volume: the same drag reaches 100 %.
# COUNTER-PROOFS: (a) a fuiscene that forgets the held control on a rebuild must stop after the first step of 1 and 5;
#   (b) an app host that only passes on moves above the canvas must miss 2.
#
# Usage: bash tools/sliderhold/run.sh        (about 30 s; the counter-proofs build the committed tree)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/mutant.sh
T=$(mktemp -d)
trap 'for m in rebuild canvas; do git worktree remove --force "$T/$m" >/dev/null 2>&1; done; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
want() { [ "$2" = "$3" ] && ok "$1: $2" || bad "$1: got '$2', expected '$3'"; }

MOUSE_PAGE=15
MOUSE_SPEED_RANGE="10 400"

settings() { # <tree> <tag> <pointer script>
    (cd "$1" && SETTINGSPREVIEW_CACHE="$T/cache-$(basename "$1")" bash tools/settingspreview/run.sh $MOUSE_PAGE fake=mouse out="$T/$2" pointer="$3") > "$T/$2.log" 2>&1
}
panel() { # <tree> <tag> <pointer script>
    (cd "$1" && OSUMRUN_POINTER="$3" bash tools/panelpreview/run.sh out="$T/$2" 0) > "$T/$2.log" 2>&1
}
speeds() { grep -ao 'mouse speed=[0-9]*' "$T/$1/page-$MOUSE_PAGE.log" 2>/dev/null | cut -d= -f2 | uniq | tail -n +2 | xargs; }
volumes() { grep -ao '^qs: vol=[0-9]*' "$T/$1/panel-0.log" 2>/dev/null | cut -d= -f2 | uniq | xargs; }
# The app reports the mouse settings only when one was changed.
switched() { grep -ao 'mouse speed=[0-9]* accel=[0-9]*' "$T/$1/page-$MOUSE_PAGE.log" | tail -1 | sed 's/.*accel=//' | grep . || echo untouched; }
count() { set -- $1; echo $#; }
last() { echo "${1##* }"; }

# drag <x> <y> <dx> <dy> <steps>: hover, press, <steps> moves of (dx, dy), release there, one plain move elsewhere.
drag() {
    local x=$1 y=$2 k s="$1,$2,0 $1,$2,1"
    for ((k = 1; k <= $5; k++)); do s="$s $((x + k * $3)),$((y + k * $4)),1"; done
    echo "$s $((x + $5 * $3)),$((y + $5 * $4)),0 200,20,0"
}

# Both programs once without a script: where are the controls?
settings . look "" &
panel . look-panel "" &
wait
# The first bar of the page is the pointer speed; the first switch the pointer precision.
read -r sx sy sw sh <<< "$(grep -a 'rect name=w' "$T/look/page-$MOUSE_PAGE.log" | sed -E 's/.* x=([0-9]+) y=([0-9]+) w=([0-9]+) h=([0-9]+) .*/\1 \2 \3 \4/' | awk '$3 > 200 && $4 == 20' | sort -n -k2 | head -1)"
read -r tx ty tw th <<< "$(grep -a 'rect name=w' "$T/look/page-$MOUSE_PAGE.log" | sed -E 's/.* x=([0-9]+) y=([0-9]+) w=([0-9]+) h=([0-9]+) .*/\1 \2 \3 \4/' | awk '$3 == 50 && $4 == 33' | sort -n -k2 | head -1)"
read -r vx vy vw vh <<< "$(grep -a 'slider vol' "$T/look-panel/panel-0.log" | tail -1 | sed -E 's/.* x=([0-9]+) y=([0-9]+) w=([0-9]+) h=([0-9]+).*/\1 \2 \3 \4/')"
if [ -z "${sx:-}" ] || [ -z "${tx:-}" ] || [ -z "${vx:-}" ]; then
    echo "sliderhold: controls not found (slider '${sx:-}', switch '${tx:-}', volume '${vx:-}')"; tail -5 "$T/look.log" "$T/look-panel.log"; exit 1
fi
grab_x=$((sx + sw / 4)) grab_y=$((sy + sh / 2))
vol_x=$((vx + 10)) vol_y=$((vy + vh / 2))
UP_RIGHT=$(drag $grab_x $grab_y 10 -5 18)
OUTSIDE="$grab_x,$grab_y,0 $grab_x,$grab_y,1 $((sx + sw / 2)),$grab_y,1 -300,-200,1 3000,900,1 3000,900,0"
VOLUME=$(drag $vol_x $vol_y 20 -8 $(((vw - 20) / 20 + 1)))
on_switch="$((tx + tw / 2)),$((ty + th / 2))"
SLIP_OFF="$on_switch,0 $on_switch,1 600,600,1 600,600,0"
CLICK="$on_switch,0 $on_switch,1 $on_switch,0"

echo "== this tree"
settings . up "$UP_RIGHT" & settings . out "$OUTSIDE" & settings . slip "$SLIP_OFF" & settings . click "$CLICK" & panel . vol "$VOLUME" &
wait
v=$(speeds up)
want "pointer speed changes on every one of the 18 steps, 90 px off the bar" "$(count "$v")" 18
end=$((10 + (grab_x + 180 - sx - 10) * 390 / (sw - 20)))
[ "$(last "$v")" -ge $((end - 3)) ] && [ "$(last "$v")" -le $((end + 3)) ] && ok "it ends below the pointer: $(last "$v") %" || bad "end value $(last "$v"), expected about $end"
want "outside the window: down to the minimum, up to the maximum" "$(speeds out | cut -d' ' -f2-)" "$MOUSE_SPEED_RANGE"
want "switch released elsewhere stays off" "$(switched slip)" untouched
want "switch clicked goes on" "$(switched click)" 1
want "volume in quick settings reaches the end" "$(last "$(volumes vol)")" 100
[ -n "$(volumes vol)" ] || tail -5 "$T/vol.log" "$T/vol/panel-0.log"

echo "== counter-proof a: the held control is forgotten on a rebuild"
mutant_tree "$T/rebuild" kernel/user/fuiscene/fshold.fi give_back 'return' || { echo "mutant tree failed"; exit 1; }
echo "== counter-proof b: the app host drops moves outside the canvas"
mutant_tree "$T/canvas" kernel/user/fuiapp/host/axtree/haxmove.fi held_move 'if px < 0 || py < 0 { return true }' || { echo "mutant tree failed"; exit 1; }
settings "$T/rebuild" m-up "$UP_RIGHT" & panel "$T/rebuild" m-vol "$VOLUME" & settings "$T/canvas" m-out "$OUTSIDE" &
wait
n=$(count "$(speeds m-up)"); [ "$n" -ge 1 ] && [ "$n" -le 2 ] && ok "a: pointer speed stops after $n step(s)" || bad "counter-proof a: $n steps"
n=$(last "$(volumes m-vol)"); [ -n "$n" ] && [ "$n" -lt 50 ] && ok "a: volume stops at $n" || bad "counter-proof a: volume '$n'"
case " $(speeds m-out) " in "  "|*" 10 "*) bad "counter-proof b: '$(speeds m-out)'" ;; *) ok "b: never reaches the minimum ($(speeds m-out))" ;; esac

echo "sliderhold: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
