# SPDX-License-Identifier: GPL-2.0-only
# tools/lib/instgui.sh -- drive the GUI installer in QEMU like a person (click, type, confirm dialogs).
# Source it, then set INSTGUI_SER (serial log), INSTGUI_SOCK (QEMU monitor socket) and INSTGUI_TMP (scratch dir).
# Rect positions come from the "installer: rect id=<n> kind=<k> x= y= w= h=" lines the installer prints at start.

# Window origin of the wig app inside the 1280x800 screen (wm places the first window there).
INSTGUI_WIN_X=42
INSTGUI_WIN_Y=62
# Rect kinds printed by the installer: 2 = button, 4 = entry, 7 = tab (order: whole / beside / reuse).
INSTGUI_KIND_BUTTON=2
INSTGUI_KIND_ENTRY=4
INSTGUI_KIND_TAB=7

instgui_clean() { tr -d '\000' < "$INSTGUI_SER" 2>/dev/null; }

# Center of the n-th rect of a kind ("last" = the last one), as "x,y" screen coordinates.
instgui_rect() {
    local kind=$1 nth=$2 sel
    [ "$nth" = last ] && sel='$p' || sel="${nth}p"
    instgui_clean | grep -aoE "installer: rect id=[0-9]+ kind=$kind x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+" | sed -n "$sel" \
        | awk -v ox="$INSTGUI_WIN_X" -v oy="$INSTGUI_WIN_Y" '{ split($5,a,"="); split($6,b,"="); split($7,c,"="); split($8,d,"=");
            printf "%d,%d", ox + a[2] + c[2]/2, oy + b[2] + d[2]/2 }'
}

instgui_mon() {
    printf '%s\n' "$@" > "$INSTGUI_TMP/m.txt"
    python3 tools/wm/monitor.py "$INSTGUI_SOCK" "$INSTGUI_TMP/m.txt" > "$INSTGUI_TMP/m.log" 2>&1
}

instgui_click() {
    python3 tools/themestore/click.py "$1" > "$INSTGUI_TMP/c.txt"
    python3 tools/wm/monitor.py "$INSTGUI_SOCK" "$INSTGUI_TMP/c.txt" > "$INSTGUI_TMP/c.log" 2>&1
    sleep 1
}

instgui_keys() { local k; for k in "$@"; do instgui_mon "sendkey $k"; sleep 0.35; done; sleep 1; }

instgui_type() { local s=$1 i; for ((i = 0; i < ${#s}; i++)); do instgui_keys "${s:i:1}"; done; }

# Waits up to $2 seconds for a serial line matching the grep pattern $1 (returns 1 on timeout or QEMU exit).
instgui_wait() {
    local pat=$1 limit=$2 i=0
    while [ $i -lt $((limit * 2)) ]; do
        instgui_clean | grep -aq "$pat" && return 0
        [ -n "${INSTGUI_QP:-}" ] && ! kill -0 "$INSTGUI_QP" 2>/dev/null && return 1
        sleep 0.5; i=$((i + 1))
    done
    return 1
}

# Account name only (a passwordless account is allowed and turns the button on), then Install and the confirm
# dialogs. Entries past the first changed order over time (device name, edition), so the gate does not rely on them.
instgui_install() {
    local name=$1 n
    instgui_click "$(instgui_rect "$INSTGUI_KIND_ENTRY" 1)"; instgui_type "$name"
    instgui_click "$(instgui_rect "$INSTGUI_KIND_BUTTON" last)"
    for n in 1 2; do
        instgui_wait "^installer: ask=$n" 60 && instgui_keys ret
    done
}
