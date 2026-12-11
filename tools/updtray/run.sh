#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/updtray/run.sh -- the tray item "update ready, restart needed" (kernel/user/sysupd/updtray.fi -> bar).
#
#   bash tools/updtray/run.sh              UPDTRAY_OUT=<dir> keeps pictures + serial logs
#
# The registry line is built from the strings of updtray.fi itself, so the gate and the publisher cannot drift apart.
# Boot A (German, item pinned to the bar): the bar reports the app icon, it is inked and centred; hover shows a tooltip; right
#   click opens the menu (restart + open); left click runs "/bin/settings page=14" (the Updates page opens).
# Boot O (item left in the overflow): the tooltip is TRANSLATED ("Update bereit ... Build 8442"), not the raw @key text.
# COUNTER-PROOFS: boot N has no registry line -> no app icon at all; boot M (mutant: the bar's special glyph switched off)
#   draws a different glyph in the same cell.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/mutant.sh
TMPD=$(mktemp -d)
BT="$TMPD/mutant"
trap 'rm -rf "$TMPD"; git worktree remove --force "$BT" >/dev/null 2>&1' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify"
PIX=tools/trayapps/pixels.py
SRC=kernel/user/sysupd/updtray.fi
BUILD=8442

lit() { # <NAME> -> the text of `static mut NAME: [u8; N] = "text\0"`
    sed -n "s/^static mut $1: \[u8; [0-9]*\] = \"\(.*\)\\\\0\"\$/\1/p" "$SRC" | head -n 1
}
ICON=$(sed -n 's/^const SETTINGS_UPDATES *: u64 = \(0x[0-9A-Fa-f]*\).*/\1/p' lib/icons.fi)
[ -n "$ICON" ] && [ -n "$(lit TIP_HEAD)" ] && [ -n "$(lit CMD_OPEN)" ] || { echo "cannot read the publisher strings"; exit 1; }
printf 'update|%d|%s%s|%s|||%s|%s||\n' "$ICON" "$(lit TIP_HEAD)" "$BUILD" "$(lit CMD_OPEN)" "$(lit LABEL_RESTART)" "$(lit CMD_RESTART)" > "$TMPD/tray.items"

cat > "$TMPD/dreh_a.txt" <<'SCRIPT'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 8
foto 00-bar
fahreauf trayapp0
warte 4
foto 01-tip
marke 'traypop: menu id='
rklickauf trayapp0
warteneu 'traypop: menu id=' || 15
warte 3
foto 02-menu
taste esc
warte 3
klickauf trayapp0
warteauf 'traypop: click id=' || 20
warte 12
foto 03-settings
SCRIPT
cat > "$TMPD/dreh_bar.txt" <<'SCRIPT'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 8
foto 00-bar
SCRIPT
cat > "$TMPD/dreh_o.txt" <<'SCRIPT'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 8
klickauf chevron
warteauf 'traypop: open' || 25
warte 3
foto 01-popup
SCRIPT

boot() { # name script seed tbextra [tree]
    local O="$TMPD/o-$1" tree="${5:-.}" extra=""
    [ "$3" = yes ] && extra="/run/ /run/tray.items=$TMPD/tray.items@0644"
    (cd "$tree" && DESIGNBUILD="$TMPD/build-$1" EH_MKFS_EXTRA="$extra" bash tools/design/eh6.sh "$O" res=1280x800 accel=kvm mode=light \
        uiscale=1 lang=de progs="$PROGS" tbextra="$4" drehbuch="$2" > "$TMPD/o-$1.log" 2>&1 < /dev/null)
    if [ -n "${UPDTRAY_OUT:-}" ]; then mkdir -p "$UPDTRAY_OUT/$1"; cp "$O"/*.ppm "$O/serial.txt" "$TMPD/o-$1.log" "$UPDTRAY_OUT/$1/" 2>/dev/null; fi
}

mutant_tree "$BT" kernel/user/taskbar/paint/tbpupdate.fi is_update_icon "return false" || { echo "mutant tree failed"; exit 1; }
boot a "$TMPD/dreh_a.txt" yes "tray_chevron=1;tray_apps=update:1" &
boot o "$TMPD/dreh_o.txt" yes "tray_chevron=1" &
boot n "$TMPD/dreh_bar.txt" no "tray_chevron=1;tray_apps=update:1" &
boot m "$TMPD/dreh_bar.txt" yes "tray_chevron=1;tray_apps=update:1" "$BT" &
wait
SA="$TMPD/o-a/serial.txt"
if [ ! -s "$SA" ]; then bad "A: no serial log: $(tail -n 3 "$TMPD/o-a.log" | tr '\n' ' ')"; echo "UPDTRAY: $pass passed, $fail failed"; exit 1; fi
has() { grep -aq -- "$2" "$1"; }

has "$SA" 'taskbar: app icon 0 ' && ok "A: the bar reports the update icon" || bad "A: no 'taskbar: app icon 0'"
r=$(python3 -I $PIX rect "$SA" 0)
if [ "$r" = none ]; then bad "A: no app rect"; else
    read -r x y w h <<< "$r"
    read -r colours inked cx2 cy2 <<< "$(python3 -I $PIX ink "$TMPD/o-a/00-bar.ppm" "$x" "$y" "$w" "$h")"
    [ "$colours" -ge 4 ] && [ "$inked" -ge 20 ] && ok "A: the glyph is inked ($colours colours, $inked px)" || bad "A: flat cell ($colours colours, $inked px)"
    [ "${cx2#-}" -le 4 ] && [ "${cy2#-}" -le 4 ] && ok "A: the glyph is centred (off by $cx2/$cy2 half px)" || bad "A: glyph off centre ($cx2/$cy2 half px)"
    d=$(python3 -I $PIX diff "$TMPD/o-a/00-bar.ppm" "$TMPD/o-a/01-tip.ppm" 0 0 1280 800)
    [ "$d" -gt 200 ] && ok "A: hovering the icon draws a tooltip ($d px)" || bad "A: no tooltip ($d px)"
    if [ -s "$TMPD/o-m/00-bar.ppm" ]; then
        dm=$(python3 -I $PIX diff "$TMPD/o-a/00-bar.ppm" "$TMPD/o-m/00-bar.ppm" "$x" "$y" "$w" "$h")
        [ "$dm" -gt 30 ] && ok "COUNTER-PROOF M: without the special case the cell shows another glyph ($dm px)" || bad "COUNTER-PROOF M: same glyph ($dm px)"
    else bad "COUNTER-PROOF M: no picture of the mutant"; fi
fi
has "$SA" 'traypop: menu id=' && ok "A: right click opens the item menu" || bad "A: no item menu"
d2=$(python3 -I $PIX diff "$TMPD/o-a/01-tip.ppm" "$TMPD/o-a/02-menu.ppm" 0 0 1280 800)
[ "$d2" -gt 500 ] && ok "A: the menu is in the picture ($d2 px)" || bad "A: menu changed only $d2 px"
has "$SA" 'traypop: click id=[0-9]* owner=update' && ok "A: a left click reports the owner 'update'" || bad "A: no click line"
d3=$(python3 -I $PIX diff "$TMPD/o-a/02-menu.ppm" "$TMPD/o-a/03-settings.ppm" 0 0 1280 800)
[ "$d3" -gt 20000 ] && ok "A: the click opened a window (Settings, $d3 px)" || bad "A: no window after the click ($d3 px)"
has "$SA" 'settings: ' && ok "A: Settings started (serial)" || bad "A: no settings line"

SO="$TMPD/o-o/serial.txt"
if [ -s "$SO" ]; then
    has "$SO" "traypop: item .*owner=update tip=Update bereit" && ok "O: the tooltip is translated ('Update bereit ...')" || bad "O: tooltip not translated: $(grep -a 'owner=update' "$SO" | head -n 1 | cut -c1-120)"
    has "$SO" "tip=.*Build $BUILD" && ok "O: the tooltip names build $BUILD" || bad "O: no build number in the tooltip"
    has "$SO" 'tip=@' && bad "O: raw @key text reached the bar" || ok "O: no raw @key text in any tooltip"
else bad "O: no serial log"; fi

SN="$TMPD/o-n/serial.txt"
if [ -s "$SN" ]; then
    has "$SN" 'taskbar: app icon ' && bad "COUNTER-PROOF N: an app icon without the registry line" || ok "COUNTER-PROOF N: no registry line, no update icon"
else bad "COUNTER-PROOF N: no serial log"; fi
echo "UPDTRAY: $pass passed, $fail failed"
[ "$fail" = 0 ]
