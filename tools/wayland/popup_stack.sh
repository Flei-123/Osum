# SPDX-License-Identifier: GPL-2.0-only
# Section 7 of tools/wayland/popup.sh (sourced: same boot, helpers and counters). wlpop takes commands as keys
# (tools/wayland/wlpop_stack.h). "wm: popup id=N kind=K" = the window server raised a popup (1 = menu with keys).

SUB_X=90; SUB_Y=30
key() {
    printf 'sendkey %s\n' "$1" | timeout 20 socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
    sleep "${2:-3}"
}
mark() { MARK=$(wc -l < "$TMPD/ser.txt"); }
since() { tail -n +$((MARK + 1)) "$TMPD/ser.txt" | tr -cd '\11\12\15\40-\176' | tr -d '\r'; }
waitsince() { # text seconds
    local i
    for i in $(seq 1 "$2"); do since | grep -qF -- "$1" && return 0; sleep 1; done
    return 1
}
menus_raised() { since | grep -c "wm: popup id=[0-9]* kind=1"; }
popup_pos() { # sets AX, AY from the newest popup window wayd reported
    local line; line=$(clean | grep -ao "wayd: popup win c=0 x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]*" | tail -1)
    AX=$(num "$line" x); AY=$(num "$line" y)
}
red_at_popup() { shot "$TMPD/$1.ppm"; [ "$(pixels "$TMPD/$1.ppm" $((AX + 10)) $((AY + 10)))" = "224,0,0" ]; }

restore_owner() { # the switcher does not open for one shown window, so bring wlpop back through its task bar button
    local btn bar x y
    btn=$(grep -ao "taskbar: btn i=[0-9]* id=[0-9]* x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]*.* t=P" "$TMPD/ser.txt" | tail -1)
    bar=$(grep -ao "taskbar: geom .* x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]*" "$TMPD/ser.txt" | tail -1)
    x=$(( $(num "$bar" x) + $(num "$btn" x) + $(num "$btn" w) / 2 ))
    y=$(( $(num "$bar" y) + $(num "$btn" y) + $(num "$btn" h) / 2 ))
    klick "$x" "$y"; sleep 2
}

echo "== 7. popup of the window in use: menu layer and keyboard =="
klick $((PGX + 100)) $((PGY + 150))
mark; key p 4; popup_pos
[ "$(menus_raised)" -ge 1 ] && ok "a grabbing popup of a session user's wayd reaches the menu layer" \
    || bad "the popup stayed on the normal layer (no 'wm: popup ... kind=1')"
mark; key a
has "$(since)" "key 30" "keys reach the client while its menu is up"
hasnot "$(since)" "kbd leave on=parent" "the toplevel keeps wl_keyboard while the menu borrows the keys"

echo "== 7b. submenu =="
mark; key s 4
has "$(since)" "submenu up" "the client opened a submenu"
[ "$(menus_raised)" -ge 1 ] && ok "the submenu reaches the menu layer too" || bad "no menu layer for the submenu"
shot "$TMPD/sub.ppm"
px=$(pixels "$TMPD/sub.ppm" $((AX + SUB_X + 10)) $((AY + SUB_Y + 10)))
[ "$px" = "0,0,224" ] && ok "the submenu lies above its menu" || bad "submenu pixel is $px (want 0,0,224)"
mark; key alt-tab 5
has "$(since)" "wm: switcher open n=2" "neither menu nor submenu is in Alt+Tab"
ORDER=$(since | grep -ao "wlpop\[P\]: \(submenu\|popup\) done" | awk '{print $2}' | tr '\n' ' ')
[ "$ORDER" = "submenu popup " ] && ok "turning to another window closes submenu first, then menu" \
    || bad "after Alt+Tab: popup_done order '$ORDER' (want 'submenu popup')"
red_at_popup gone && bad "the menu is still on the screen after Alt+Tab" || ok "the menu left the screen"

echo "== 7c. popup of a window that is not in use, then its owner is minimised =="
key alt-tab 5
mark; key l 1; key alt-tab 2
waitsince "late popup up" 20 && ok "the unfocused client opened a popup" || bad "no late popup"
sleep 1
[ "$(menus_raised)" = 0 ] && ok "COUNTER-PROOF: a background popup gets no menu layer" || bad "a background popup was raised"
key a 2
hasnot "$(since)" "key 30" "COUNTER-PROOF: a background popup gets no keys"
waitsince "popup done" 20 && ok "minimising the owner takes its popup down" || bad "the popup outlived its minimised owner"
sleep 3
popup_pos; red_at_popup late && bad "pixels of the popup of a minimised window remain" || ok "nothing of it is left on the screen"

echo "== 7d. minimise with the menu open =="
restore_owner
mark; key p 4; popup_pos
red_at_popup before_min && ok "the menu is up again after the window came back" || bad "no menu before minimising"
mark; key m 5
has "$(since)" "popup done" "minimising closes the open menu"
red_at_popup after_min && bad "the menu is still on the screen" || ok "the menu went with its window"

echo "== 7e. the owner dies with its menu open =="
restore_owner
mark; key p 4; popup_pos; key s 4
red_at_popup before_death && ok "menu and submenu are up" || bad "no menu before the client dies"
mark; key q 6
has "$(since)" "quitting with popups open" "the client exited without closing anything"
red_at_popup after_death && bad "a popup outlived its program" || ok "no popup outlives its program"
mark; key alt-tab 4
hasnot "$(since)" "wm: switcher open n=2" "only one program window is left, no ghost entry"
