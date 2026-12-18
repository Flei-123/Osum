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
import math
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # python -I does not add the script directory

import flatmeasure as fm  # noqa: E402
import measure as m  # noqa: E402

PHOTOS = ("start", "rest", "hover", "selhover", "pressed", "rest2", "sehover", "sefocus")
HOME, SYSTEM, FIELD = "tab39", "taby", "wdu"        # rect names of the Settings window (settings: rect name=...)
NAV_RADIUS_PT, FIELD_RADIUS_PT = 6, 4               # fuiscene.rtok(6) of the sidebar entries; theme r_field
HOVER_DELTA = (3, 40)                               # luma change of a hovered entry: subtle but visible, never a block
PRESS_EXTRA = 2
SELECT_TINT = (8, 70)                               # R - G gain of a selected entry (accent hint, not a block)
SELECT_LUMA_MAX = 45
RECT = re.compile(rb"settings: rect name=(\w+) x=\d+ y=\d+ w=(\d+) h=(\d+) ax=(\d+) ay=(\d+)")
RIM_PROBE_ROWS = 2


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


def check_shapes(pics, boxes, rep):
    cases = (("hover", HOME, "rest2"), ("pressed", HOME, "rest2"), ("selhover", SYSTEM, "rest2"), ("rest", SYSTEM, "start"))
    for photo, name, ref in cases:
        ink, hole = fm.shape_violations(pics[photo], pics[ref], boxes[name])
        if ink or fm.edge_ink(pics[photo], pics[ref], boxes[name]):
            rep.fail("corner-ink", "%s/%s: changed pixels outside the arc of the entry (%d at the corners)" % (photo, name, ink))
        if hole:
            rep.fail("corner-hole", "%s/%s: %d unchanged pixels inside the arc of the entry" % (photo, name, hole))
    ink, _ = fm.shape_violations(pics["sehover"], pics["rest2"], boxes[FIELD])
    if ink or fm.edge_ink(pics["sehover"], pics["rest2"], boxes[FIELD]):
        rep.fail("field-ink", "hovering the search field changes pixels outside its rounded shape (%d at the corners)" % ink)


def luma_delta(pics, boxes, scale, photo, name, ref):
    a = fm.body_sample(pics[photo], boxes[name], scale)
    b = fm.body_sample(pics[ref], boxes[name], scale)
    return [x - y for x, y in zip(a, b)]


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


def rim_range(pic, ref, box):
    """(min, max) arc distance of the accent pixels a state added in the corner squares."""
    spread = [box.arc_distance(px, py) for px, py in fm.accent_cells(pic, ref, box)
              if min(abs(px - box.x0), abs(px - box.x1)) <= box.radius + 2 and min(abs(py - box.y0), abs(py - box.y1)) <= box.radius + 2]
    return (min(spread), max(spread)) if spread else (0.0, 0.0)


def check_selected(pics, boxes, scale, rep):
    delta = luma_delta(pics, boxes, scale, "rest", SYSTEM, "start")
    tint = delta[0] - delta[1]
    rep.info("selected entry: R-G gain %.1f, luma change %.1f" % (tint, m.luma(delta)))
    if not SELECT_TINT[0] <= tint <= SELECT_TINT[1]:
        rep.fail("selected-tint", "R-G gain %.1f of the selected entry, wanted %s" % (tint, SELECT_TINT))
    if abs(m.luma(delta)) > SELECT_LUMA_MAX:
        rep.fail("selected-tint", "selected entry luma changes by %.1f" % m.luma(delta))
    box, pic, ref = boxes[SYSTEM], pics["rest"], pics["start"]
    mid_x = (box.x0 + box.x1) // 2
    for k in range(RIM_PROBE_ROWS):
        if not any(m.reddish(pic.at(mid_x, y)) for y in (box.y0 + k, box.y1 - k)):
            rep.fail("selected-rim", "no accent rim on the top and bottom edge of the selected entry")
            break
    low, high = rim_range(pic, ref, box)
    thick = max(1, round(scale))
    if low < -(thick + 1.2) or high > fm.ARC_SLACK_PX:
        rep.fail("selected-rim", "the accent rim leaves the arc band (%.1f..%.1f px, thickness %d)" % (low, high, thick))


def check_field_focus(pics, boxes, rep):
    box = boxes[FIELD]
    cells = fm.accent_cells(pics["sefocus"], pics["rest2"], box)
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
    check_shapes(pics, boxes, rep)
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
