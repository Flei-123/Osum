#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Flat surface state check: sidebar entries of the Settings window and its search field keep ONE shape in every state.

usage: flatcheck.py <dir with start/rest/hover/selhover/pressed/rest2/sehover/sefocus .ppm and serial.txt> <scale> <dark|light>
       flatcheck.py --selftest
Photos (Settings, System page selected by a click, mouse parked away unless noted):
  start     Home selected                         rest      System selected
  hover     Home hovered                          selhover  System selected + hovered
  pressed   Home pressed                          rest2     System selected, nothing hovered (reference of every state)
  sehover   search field hovered                  sefocus   search field focused
Claims (what tools/surfacestate/run.sh expects its counter-proofs to trip): corner-ink, corner-hole, hover-brightness,
pressed-brightness, selected-tint, selected-rim, field-ink, field-focus. Prints `FAIL <claim>: ...`; exit status 1 on any FAIL.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # python -I does not add the script directory

import flatmeasure as fm  # noqa: E402
import measure as m  # noqa: E402

PHOTOS = ("start", "rest", "hover", "selhover", "pressed", "rest2", "sehover", "sefocus")
HOME, SYSTEM, FIELD = "tab39", "taby", "wdu"        # rect names of the Settings window (settings: rect name=...)
NAV_RADIUS_PT, FIELD_RADIUS_PT = 4, 3               # r_button of an `ftile` node in EVERY state; the fUi field is drawn at 3.3 x scale (3 is the safe bound)
HOVER_DELTA = (3, 40)                               # luma change of a hovered entry: subtle but visible, never a block
PRESS_EXTRA = 2
SELECT_TINT = (8, 70)                               # R - G gain of a selected entry (accent hint, not a block)
SELECT_LUMA_MAX = 45
RIM_REDNESS = 40                                    # R - G above the tinted body of a pixel that belongs to the accent rim
CORNER_ERROR_MAX = 2.0                              # summed coverage error of the corner squares per scale step (pixels)
RECT = re.compile(rb"settings: rect name=(\w+) x=\d+ y=\d+ w=(\d+) h=(\d+) ax=(\d+) ay=(\d+)")


class Report:
    def __init__(self):
        self.failures, self.infos = [], []

    def fail(self, claim, text):
        self.failures.append("FAIL %s: %s" % (claim, text))

    def info(self, text):
        self.infos.append("INFO %s" % text)


def read_boxes(serial_path, scale):
    """Last reported screen box of the three elements, with their corner radius in pixels."""
    last = {}
    for line in open(serial_path, "rb").read().splitlines():
        found = RECT.search(line)
        if found:
            last[found.group(1).decode()] = tuple(int(found.group(i)) for i in (4, 5, 2, 3))
    radii = {HOME: NAV_RADIUS_PT, SYSTEM: NAV_RADIUS_PT, FIELD: FIELD_RADIUS_PT}
    boxes = {}
    for name, radius_pt in radii.items():
        if name not in last:
            raise SystemExit("FAIL rects: no `settings: rect name=%s` line in the serial log" % name)
        x, y, w, h = last[name]
        boxes[name] = fm.Box(x, y, w, h, round(radius_pt * scale))
    return boxes


def inset_px(scale):
    """List-row tiles sit sp(1) inside their node (fssurface.ftile_inset)."""
    return round(scale)


def luma_delta(pics, boxes, scale, photo, name, ref):
    a = fm.body_sample(pics[photo], boxes[name], scale)
    b = fm.body_sample(pics[ref], boxes[name], scale)
    return [x - y for x, y in zip(a, b)]


def check_shapes(pics, boxes, scale, sign, rep):
    shape_cases = (("hover", HOME), ("pressed", HOME), ("selhover", SYSTEM))
    for photo, name in shape_cases:
        box = boxes[name]
        full = sign * m.luma(luma_delta(pics, boxes, scale, photo, name, "rest2"))
        if full < 1:
            continue                      # reported by hover-brightness
        pic, ref = pics[photo], pics["rest2"]
        body = fm.body_sample(ref, box, scale)
        # the accent rim of a selected entry lies over the wash: pixels much redder than the tinted body are rim
        redder = lambda x, y: (ref.at(x, y)[0] - ref.at(x, y)[1]) - (body[0] - body[1]) >= RIM_REDNESS
        rim = lambda x, y: any(redder(x + dx, y + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1))   # the rim and its blend pixels
        excess, deficit = fm.corner_error(box.inset(inset_px(scale)), lambda x, y: fm.luma_change(pic, ref, x, y, sign), full, skip=rim)
        rep.info("%s/%s corner error: excess %.1f, deficit %.1f" % (photo, name, excess, deficit))
        if excess > CORNER_ERROR_MAX * scale:
            rep.fail("corner-ink", "%s/%s: the state paints %.1f px too much at the corners (outside the arc)" % (photo, name, excess))
        if deficit > CORNER_ERROR_MAX * scale:
            rep.fail("corner-hole", "%s/%s: the state misses %.1f px inside the arc at the corners" % (photo, name, deficit))
        if fm.edge_ink(pic, ref, box, fm.cursor_box(box, scale)):
            rep.fail("corner-ink", "%s/%s: changed pixels outside the box of the entry" % (photo, name))
    check_field_hover(pics, boxes[FIELD], scale, rep)


def field_ink(pic, ref, box, scale):
    """Changed pixels clearly outside the rounded outline of the field (corner squares) or beyond its edges."""
    mask = fm.cursor_box(box, scale)
    ink = 0
    for px, py in set(box.corner_cells(extra=fm.EDGE_MARGIN_PX)):
        if not (mask[0] <= px <= mask[2] and mask[1] <= py <= mask[3]) and box.arc_distance(px, py) > fm.ARC_SLACK_PX \
                and fm.changed(pic, ref, px, py):
            ink += 1
    return ink + fm.edge_ink(pic, ref, box, mask)


def check_field_hover(pics, box, scale, rep):
    ink = field_ink(pics["sehover"], pics["rest2"], box, scale)
    if ink:
        rep.fail("field-ink", "hovering the search field changes %d pixels outside its rounded shape" % ink)


def check_hover_press(pics, boxes, scale, sign, rep):
    hover = sign * m.luma(luma_delta(pics, boxes, scale, "hover", HOME, "rest2"))
    press = sign * m.luma(luma_delta(pics, boxes, scale, "pressed", HOME, "rest2"))
    selhover = sign * m.luma(luma_delta(pics, boxes, scale, "selhover", SYSTEM, "rest2"))
    rep.info("entry luma change (towards the text colour): hover %.1f, pressed %.1f, selected+hover %.1f" % (hover, press, selhover))
    if not HOVER_DELTA[0] <= hover <= HOVER_DELTA[1]:
        rep.fail("hover-brightness", "hover changes the entry by %.1f, wanted %s" % (hover, HOVER_DELTA))
    if press < hover + PRESS_EXTRA:
        rep.fail("pressed-brightness", "pressed %.1f is not stronger than hover %.1f" % (press, hover))
    if selhover < HOVER_DELTA[0]:
        rep.fail("hover-brightness", "a selected entry does not react to hover (%.1f)" % selhover)


def ring_expected(outer, thick):
    """Expected coverage of a rim `thick` px wide on the outline of `outer` (outer shape minus the shape inside it)."""
    inner = fm.Box(outer.x0 + thick, outer.y0 + thick, outer.x1 - outer.x0 + 1 - 2 * thick, outer.y1 - outer.y0 + 1 - 2 * thick,
                   max(outer.radius - thick, 0))
    return lambda px, py: max(outer.coverage(px, py) - inner.coverage(px, py), 0.0)


def check_selected(pics, boxes, scale, rep):
    delta = luma_delta(pics, boxes, scale, "rest", SYSTEM, "start")
    tint = delta[0] - delta[1]
    rep.info("selected entry: R-G gain %.1f, luma change %.1f" % (tint, m.luma(delta)))
    if not SELECT_TINT[0] <= tint <= SELECT_TINT[1]:
        rep.fail("selected-tint", "R-G gain %.1f of the selected entry, wanted %s" % (tint, SELECT_TINT))
    if abs(m.luma(delta)) > SELECT_LUMA_MAX:
        rep.fail("selected-tint", "selected entry luma changes by %.1f" % m.luma(delta))
    check_rim(pics["rest"], pics["start"], boxes[SYSTEM].inset(inset_px(scale)), tint, scale, rep)


def check_rim(pic, ref, outer, tint, scale, rep):
    thick = 1                              # fUi borders are 1 px at every scale (theme border_w is not scaled)
    mid_x = (outer.x0 + outer.x1) // 2
    top = max(fm.accent_gain(pic, ref, mid_x, outer.y0 + k) for k in range(thick + 1))
    bottom = max(fm.accent_gain(pic, ref, mid_x, outer.y1 - k) for k in range(thick + 1))
    if min(top, bottom) < tint + fm.CHANGE_TOL * 2:
        rep.fail("selected-rim", "no accent rim on the top and bottom edge of the selected entry (%.0f / %.0f)" % (top, bottom))
        return
    full = min(top, bottom) - tint
    excess, deficit = fm.corner_error(outer, lambda x, y: fm.accent_gain(pic, ref, x, y) - tint, full, right_only=True,
                                      expected_of=ring_expected(outer, thick))
    rep.info("rim corner error: excess %.1f, deficit %.1f" % (excess, deficit))
    if excess + deficit > fm.CORNER_ERROR_RIM_MAX * scale:
        rep.fail("selected-rim", "the accent rim leaves the arc band at the corners (error %.1f px)" % (excess + deficit))


def check_field_focus(pics, boxes, rep):
    box = boxes[FIELD]
    ref, pic = pics["rest2"], pics["sefocus"]
    cells = [(px, py) for py in range(box.y0 - fm.EDGE_MARGIN_PX, box.y1 + fm.EDGE_MARGIN_PX + 1)
             for px in range(box.x0 - fm.EDGE_MARGIN_PX, box.x1 + fm.EDGE_MARGIN_PX + 1)
             if m.reddish(pic.at(px, py)) and not m.reddish(ref.at(px, py))]
    if len(cells) < (box.x1 - box.x0) // 2:
        rep.fail("field-focus", "the focused search field shows no accent line (%d accent pixels)" % len(cells))
        return
    outside = sum(1 for px, py in cells if box.arc_distance(px, py) > fm.ARC_SLACK_PX)
    if outside:
        rep.fail("field-focus", "%d accent pixels of the focus line lie outside the rounded field" % outside)


def run(directory, scale, mode):
    rep = Report()
    pics = {name: m.Pic(os.path.join(directory, name + ".ppm")) for name in PHOTOS}
    boxes = read_boxes(os.path.join(directory, "serial.txt"), scale)
    sign = 1 if mode == "dark" else -1
    check_shapes(pics, boxes, scale, sign, rep)
    check_hover_press(pics, boxes, scale, sign, rep)
    check_selected(pics, boxes, scale, rep)
    check_field_focus(pics, boxes, rep)
    for line in rep.infos + rep.failures:
        print(line)
    return 1 if rep.failures else 0


def main():
    if sys.argv[1:] == ["--selftest"]:
        import flatselftest
        return flatselftest.run()
    d, scale, mode = sys.argv[1:4]
    return run(d, float(scale), mode)


if __name__ == "__main__":
    sys.exit(main())
