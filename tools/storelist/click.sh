# SPDX-License-Identifier: GPL-2.0-only
# Row checks of the store list view; sourced by tools/store/run.sh (STORE_FIT_CLICK=1, after the rect check).
# Uses the helpers of tools/store/winlib.sh and the files geom.txt / rects.txt written by the fit check.
# 0. The rows are complete on the picture taken before the first input (s1-grid).
# 1. Counter-probe: a tap on the empty list area under the last row opens nothing.
# 2. A tap on a blank spot of the first row (not on its text, not on a button) opens the detail page.
click_point() { # <row|below>
    wclean > "$TMPD/trace.txt"
    python3 -I tools/storelist/clickpoint.py "$1" "${STORE_EXPECT_SCALE:-${STORE_SCALE:-1}}" "$TMPD/geom.txt" "$TMPD/rects.txt" "$TMPD/trace.txt"
}

rows_settled_check() {
    local line
    wclean > "$TMPD/trace.txt"
    line=$(python3 -I tools/storelist/rowsettled.py "${STORE_EXPECT_SCALE:-${STORE_SCALE:-1}}" "$TMPD/rects.txt" "$TMPD/trace.txt" "$TMPD/s1-grid.ppm" 2>&1 | tail -1)
    case "$line" in OK*) ok "${line#OK }";; *) bad "${line#FAIL }";; esac
}

row_click_check() {
    local below row
    below=$(click_point below); row=$(click_point row)
    if [ "$row" = none ] || [ -z "$row" ]; then bad "row click: no blank point on the first row"; return; fi
    if [ "$below" = none ]; then
        note "no free list area under the rows in this window: counter-probe skipped"
    else
        mark; set -- $below; tap "$1" "$2"; sleep 2
        sawt "Version: " && bad "counter-probe: a tap under the last row opened a detail page" || ok "counter-probe: a tap on the empty area under the rows opens nothing"
    fi
    mark; set -- $row; tap "$1" "$2"
    waitt "Version: " 10 && ok "a tap on a blank spot of the row opens its detail page" || bad "a tap on a blank spot of the row opened nothing"
    shot s3-rowclick
}
rows_settled_check
row_click_check
