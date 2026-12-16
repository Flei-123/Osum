#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Window interaction gate of Certus on OrientOS, sourced by tools/certus/run.sh (section 10).
# Needs from run.sh: its check helpers (ok, bad, num), $OUT (disk image built), $WM, $PORT, $WWW and the network variable.
#
# Per scale case (100 %, 150 %, 200 %) it boots the guest twice:
#   a) load only: finds the window on the screen from the colours of the test page (tools/certus/uishot.py), checks
#      that the guest really runs at the scale, that the page stays at 100 % (Certus scales only its own chrome, the
#      page is the user's zoom), that the chrome above the page is ONE strip with the tabs plus the toolbar (its
#      height scales; a server title bar on top of it would add about 30 pixels) and remembers the strip colour;
#   b) real PS/2 mouse through the QEMU monitor: click the blue box (the page turns red only if the button RELEASE
#      reached the page), then double click the free part of the title strip (the server maximises): the green page
#      must reach the bottom right corner of the screen and the strip must be filled up to the caption buttons
#      (a canvas left at the opening size cuts the strip off).
# Counter-probe at 100 %: the same click without the release leaves the box blue.
# Counter-run against an older Certus tree: tools/certus/uiold.sh.

UI_CASES=${CERTUS_UI_CASES:-"s100 s150 s200"}
UI_LOAD_WAIT=${CERTUS_UI_WAIT:-20}
UI_HALT=${CERTUS_UI_HALT:-90}   # seconds the window server stays up (kernel word wighalt=; the default is 5 or 20)
UI_TOOL=tools/certus/uishot.py
BOX_W=240
BOX_H=90
MIN_RED_SHARE=45          # percent of the box that must have turned red
EDGE_SLACK=12             # pixels the maximised page may stop short of the screen corner
BOX_W_SLACK=6
CHROME_H_100=62           # strip + toolbar at 100 % as measured; scales with the system scale
CHROME_H_SLACK=8
STRIP_PROBE_RIGHT=200     # logical pixels left of the page's right edge: right of the tabs, left of the caption buttons
STRIP_PROBE_DOWN=6        # logical pixels below the window top: inside the strip, above the tab shapes
EDID_MM_150="293 165"     # panel size (mm) that makes the kernel pick 150 % at 1920x1080

# ui_case <name>: sets CASE_PCT (system scale), CASE_WORDS (kernel words) and the screen size of the case. The 200 %
# screen is large so that the window is smaller than the screen before the double click.
ui_case() {
    case $1 in
        s100) CASE_PCT=100; CASE_WORDS="uiscale=1"; CASE_XRES=1280; CASE_YRES=1024 ;;
        s150) CASE_PCT=150; CASE_WORDS="edid=$(python3 -I tools/fracscale/edid.py $EDID_MM_150)"
              CASE_XRES=1920; CASE_YRES=1080 ;;
        s200) CASE_PCT=200; CASE_WORDS="uiscale=2"; CASE_XRES=2560; CASE_YRES=1440 ;;
        *) echo "ui.sh: unknown case $1" >&2; return 2 ;;
    esac
}

ui_page() {
    cat > "$WWW/ui.htm" <<HTML
<!doctype html><html><head><title>Certus UI gate</title><style>
html,body{margin:0;background:#00aa55}
#b{position:absolute;left:40px;top:60px;width:${BOX_W}px;height:${BOX_H}px;background:#0033aa}
</style></head><body><div id="b" onclick="this.style.backgroundColor='#cc0000'"></div></body></html>
HTML
}

# ui_run <name> [monitor-script]  -> $OUT/<name>.ppm (screen shot), $OUT/<name>.txt (serial), $OUT/<name>.img (disk)
# The third argument of /bin/certus is an event budget (quit after N events); 0 keeps the window open for the clicks.
ui_run() {
    local name=$1 mon=${2:-}
    cp --sparse=always -f "$OUT/platte/disk.img" "$OUT/$name.img"
    LADEN_PLATTE="$OUT/$name.img" LADEN_KILL=ja LADEN_WARTE="$UI_LOAD_WAIT" \
        LADEN_XRES=$CASE_XRES LADEN_YRES=$CASE_YRES bash tools/loader/lauf.sh "$name" \
        "$WM $NETZ $CASE_WORDS wighalt=$UI_HALT wigapp=/bin/certus,http://10.0.2.2:$PORT/ui.htm,-,0" \
        "${CERTUS_LIMIT:-1500}" "k15: start" "$mon" > "$OUT/$name.lauf" 2>&1
}

# ui_count <image> <rrggbb>  -> pixel count of the exact colour (0 when absent)
ui_count() { python3 "$UI_TOOL" bbox "$1" "$2" | awk '$1 == "none" {print 0; next} {print $5}'; }

# ui_strip_colour <image>  -> colour of the bare tab strip right of the tabs (needs $chrome_h of the load run)
ui_strip_colour() {
    python3 "$UI_TOOL" strip "$1" "$chrome_h" $((STRIP_PROBE_RIGHT * CASE_PCT / 100)) $((STRIP_PROBE_DOWN * CASE_PCT / 100))
}

# ui_check_load <case>: boots without input, checks scale / page / chrome, fills the geometry variables of the caller.
ui_check_load() {
    local c=$1 n=ui$1 want=$((CHROME_H_100 * CASE_PCT / 100)) geom
    ui_run "${n}a"
    if ! geom=$(python3 "$UI_TOOL" geom "$OUT/${n}a.ppm" 2> "$OUT/${n}a.geom.err"); then
        bad "$c: page colours not found ($(cat "$OUT/${n}a.geom.err"))"; return 1
    fi
    eval "$geom"
    ok "$c: the page is on the screen (window found from the page colours)"
    hat "$OUT/${n}a.txt" "fb: fonts pct=$CASE_PCT " "$c: the guest runs at $CASE_PCT %"
    num "$c: blue box width, the page stays at 100 % (${BOX_W} CSS px)" "$blue_w" ge $((BOX_W - BOX_W_SLACK))
    num "$c: blue box width, upper bound" "$blue_w" le $((BOX_W + BOX_W_SLACK))
    if [ "$green_x1" -ge $((screen_w - EDGE_SLACK)) ]; then
        ok "$c: the window opens as wide as the screen here, so the double click cannot show more"
    else
        num "$c: the window is not maximised before the double click (page right edge)" "$green_x1" lt $((screen_w - 100))
    fi
    num "$c: one strip with the tabs plus the toolbar above the page (device pixels)" "$chrome_h" ge $((want - CHROME_H_SLACK))
    num "$c: not two bars: chrome height, upper bound" "$chrome_h" le $((want + CHROME_H_SLACK))
    strip_before=$(ui_strip_colour "$OUT/${n}a.ppm")
}

# ui_check_click <case>: click the box, double click the strip, judge the shot (uses the geometry of ui_check_load).
ui_check_click() {
    local c=$1 n=ui$1 bx0 by0 bx1 by1 _n strip_after
    python3 "$UI_TOOL" mon "$click_x" "$click_y" "$drag_x" "$drag_y" > "$OUT/$n.mon"
    ui_run "${n}b" "$OUT/$n.mon"
    num "$c: click on the box -> the page handler ran (red pixels)" \
        "$(ui_count "$OUT/${n}b.ppm" cc0000)" ge $((BOX_W * BOX_H * MIN_RED_SHARE / 100))
    num "$c: the blue of the source is gone" "$(ui_count "$OUT/${n}b.ppm" 0033aa)" eq 0
    read -r bx0 by0 bx1 by1 _n <<< "$(python3 "$UI_TOOL" bbox "$OUT/${n}b.ppm" 00aa55)"
    if [ "$bx0" = none ]; then bad "$c: no page left after the double click"; return; fi
    num "$c: maximised, the page reaches the right screen edge" "$bx1" ge $((screen_w - EDGE_SLACK))
    num "$c: maximised, the page reaches the bottom screen edge" "$by1" ge $((screen_h - EDGE_SLACK))
    strip_after=$(ui_strip_colour "$OUT/${n}b.ppm")
    [ "$strip_after" = "$strip_before" ] \
        && ok "$c: maximised, the tab strip is filled up to the caption buttons ($strip_after)" \
        || bad "$c: maximised, the tab strip colour at the right is $strip_after, was $strip_before"
    mkdir -p "$SHOTS"; cp -f "$OUT/${n}b.png" "$SHOTS/ui-$c-maximised.png" 2>/dev/null
}

ui_scale_case() {
    local screen_w screen_h click_x click_y drag_x drag_y blue_w green_x1 green_y1 chrome_h strip_before
    ui_case "$1" || return
    ui_check_load "$1" && ui_check_click "$1"
}

ui_counter_probe() {
    local c=s100 n=uis100 screen_w screen_h click_x click_y drag_x drag_y blue_w green_x1 green_y1 chrome_h
    ui_case "$c"
    eval "$(python3 "$UI_TOOL" geom "$OUT/ui${c}a.ppm" 2>/dev/null)" || { bad "counter-probe: no geometry of the $c run"; return; }
    python3 "$UI_TOOL" mon "$click_x" "$click_y" "$drag_x" "$drag_y" --no-release > "$OUT/$n-norelease.mon"
    ui_run "ui${c}c" "$OUT/$n-norelease.mon"
    num "counter-probe: a press without release leaves the box blue" "$(ui_count "$OUT/ui${c}c.ppm" 0033aa)" gt 1000
    num "counter-probe: and no red" "$(ui_count "$OUT/ui${c}c.ppm" cc0000)" eq 0
}

ui_gate() {
    ui_page
    local c
    for c in $UI_CASES; do ui_scale_case "$c"; done
    case " $UI_CASES " in *" s100 "*) ui_counter_probe ;; esac
    rm -f "$OUT"/ui*.img
}
