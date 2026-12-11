#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Window interaction gate of Certus on OrientOS, sourced by tools/certus/run.sh (section 10).
# Needs from run.sh: ok/bad/num, $OUT (with k.mb and platte/disk.img built), $WM, $NETZ, $PORT, $WWW.
#
# Per scale (kernel word uiscale=1 and 2 = 100 % and 200 %) it boots the guest twice:
#   a) load only: finds the window on the screen from the colours of the test page (tools/certus/uishot.py), checks
#      that the page is drawn at the scale and that the chrome above it is one strip + toolbar, not a server title
#      bar on top of them (height bound; the tab text itself is not read);
#   b) real PS/2 mouse through the QEMU monitor: click the blue box (the page turns red only if the button RELEASE
#      reached the page), then double click the free part of the title strip (the server maximises): the green page
#      must reach the bottom right corner of the screen.
# Counter-probe at 100 %: the same click without the release must leave the box blue.
# NOT covered: 150 % (the guest scale comes from EDID or the integer uiscale word, QEMU's VGA has no physical size).

UI_SCALES=${CERTUS_UI_SCALES:-"1 2"}
UI_LOAD_WAIT=${CERTUS_UI_WAIT:-20}
UI_HALT=${CERTUS_UI_HALT:-90}   # seconds the window server stays up (kernel word wighalt=; the default is 5 or 20)
UI_TOOL=tools/certus/uishot.py
BOX_W=240
BOX_H=90
MIN_RED_SHARE=45          # percent of the box that must have turned red
EDGE_SLACK=12             # pixels the maximised page may stop short of the screen corner
BOX_W_SLACK=6
MAX_CHROME_H=120          # strip + toolbar at 100 %; a second server title bar on top would exceed it

ui_page() {
    cat > "$WWW/ui.htm" <<HTML
<!doctype html><html><head><title>Certus UI gate</title><style>
html,body{margin:0;background:#00aa55}
#b{position:absolute;left:40px;top:60px;width:${BOX_W}px;height:${BOX_H}px;background:#0033aa}
</style></head><body><div id="b" onclick="this.style.backgroundColor='#cc0000'"></div></body></html>
HTML
}

# ui_run <name> <scale> <extra,certus,args> [monitor-script]  -> $OUT/<name>.ppm (screen shot), $OUT/<name>.img (disk)
ui_run() {
    local name=$1 scale=$2 extra=$3 mon=${4:-}
    cp --sparse=always -f "$OUT/platte/disk.img" "$OUT/$name.img"
    LADEN_PLATTE="$OUT/$name.img" LADEN_KILL=ja LADEN_WARTE="$UI_LOAD_WAIT" \
        bash tools/loader/lauf.sh "$name" \
        "$WM $NETZ uiscale=$scale wighalt=$UI_HALT wigapp=/bin/certus,http://10.0.2.2:$PORT/ui.htm,-,1$extra" \
        "${CERTUS_LIMIT:-1500}" "k15: start" "$mon" > "$OUT/$name.lauf" 2>&1
}

# ui_count <image> <rrggbb>  -> pixel count of the exact colour (0 when absent)
ui_count() { python3 "$UI_TOOL" bbox "$1" "$2" | awk '$1 == "none" {print 0; next} {print $5}'; }

ui_scale_case() {
    local s=$1 n="ui$1" geom
    ui_run "${n}a" "$s" ""
    geom=$(python3 "$UI_TOOL" geom "$OUT/${n}a.ppm" 2> "$OUT/${n}a.geom.err") \
        && ok "scale $s: the page is on the screen (window found from the page colours)" \
        || { bad "scale $s: page colours not found ($(cat "$OUT/${n}a.geom.err"))"; return; }
    local screen_w screen_h click_x click_y drag_x drag_y blue_w green_x1 chrome_h
    eval "$geom"
    num "scale $s: blue box width in device pixels (${BOX_W} CSS px)" "$blue_w" ge $((BOX_W * s - BOX_W_SLACK))
    num "scale $s: blue box width, upper bound" "$blue_w" le $((BOX_W * s + BOX_W_SLACK))
    num "scale $s: the window is not maximised before the double click (page right edge)" "$green_x1" lt $((screen_w - 100))
    num "scale $s: browser chrome above the page (strip + toolbar, device pixels)" "$chrome_h" le $((MAX_CHROME_H * s))

    python3 "$UI_TOOL" mon "$click_x" "$click_y" "$drag_x" "$drag_y" > "$OUT/$n.mon"
    ui_run "${n}b" "$s" "" "$OUT/$n.mon"
    num "scale $s: click on the box -> the page handler ran (red pixels)" \
        "$(ui_count "$OUT/${n}b.ppm" cc0000)" ge $((BOX_W * BOX_H * s * s * MIN_RED_SHARE / 100))
    num "scale $s: the blue of the source is gone" "$(ui_count "$OUT/${n}b.ppm" 0033aa)" eq 0
    local box
    box=$(python3 "$UI_TOOL" bbox "$OUT/${n}b.ppm" 00aa55)
    set -- $box
    if [ "$1" = none ]; then bad "scale $s: no page left after the double click"; return; fi
    num "scale $s: maximised, the page reaches the right screen edge" "$3" ge $((screen_w - EDGE_SLACK))
    num "scale $s: maximised, the page reaches the bottom screen edge" "$4" ge $((screen_h - EDGE_SLACK))
    mkdir -p "$SHOTS"; cp -f "$OUT/${n}b.png" "$SHOTS/ui-scale$s-maximised.png" 2>/dev/null
}

ui_counter_probe() {
    local n=ui1
    eval "$(python3 "$UI_TOOL" geom "$OUT/${n}a.ppm" 2>/dev/null)"
    python3 "$UI_TOOL" mon "$click_x" "$click_y" "$drag_x" "$drag_y" --no-release > "$OUT/$n-norelease.mon"
    ui_run "${n}c" 1 "" "$OUT/$n-norelease.mon"
    num "counter-probe: a press without release leaves the box blue" "$(ui_count "$OUT/${n}c.ppm" 0033aa)" gt 1000
    num "counter-probe: and no red" "$(ui_count "$OUT/${n}c.ppm" cc0000)" eq 0
}

ui_gate() {
    ui_page
    local s
    for s in $UI_SCALES; do ui_scale_case "$s"; done
    case " $UI_SCALES " in *" 1 "*) ui_counter_probe ;; esac
    rm -f "$OUT"/ui?[abc].img
}
