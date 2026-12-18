#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Surface state check: every state of the task manager's performance tiles has the SAME corner shape.

usage: check.py <dir with rest/hover/selhover/pressed/rest2/focus .ppm> <scale> <dark|light> <radius px> <width px> <col_out> <col_in> <y0> <y1>
       check.py --selftest
Tiles (CPU, Memory, Disk, Network, GPU) are found in every picture; the photos show these states:
  rest      CPU selected, the rest normal         hover     Memory hovered
  selhover  CPU selected + hovered                pressed   Network pressed
  rest2     Network selected                      focus     CPU selected, GPU focused (Tab)
Prints one `FAIL <claim>: ...` line per violation; the claim names are what tools/surfacestate/run.sh expects its counter-proofs
to trip. Exit status 1 on any FAIL.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # python -I does not add the script directory

import measure as m  # noqa: E402

HOVER_DELTA = (3, 40)     # luma change of a hovered body: subtle but visible, never a block
PRESS_EXTRA = 2           # pressed must change at least this much more than hover
SELECT_TINT = (8, 70)     # R - G gain of a selected body: an accent hint, not a solid accent block
SELECT_LUMA_MAX = 45      # a selected body never turns into a white (or black) block
TILES = {"cpu": 0, "memory": 1, "disk": 2, "network": 3, "gpu": 4}
SHAPE_TILES = ("cpu", "memory", "disk", "network", "gpu")
PHOTOS = ("rest", "hover", "selhover", "pressed", "rest2", "focus")


class Report:
    def __init__(self):
        self.failures = []
        self.infos = []

    def fail(self, claim, text):
        self.failures.append("FAIL %s: %s" % (claim, text))

    def info(self, text):
        self.infos.append("INFO %s" % text)


def load(directory, radius, width, col_out, col_in, y0, y1):
    shots = {}
    for name in PHOTOS:
        pic = m.Pic(os.path.join(directory, name + ".ppm"))
        tiles = m.find_tiles(pic, col_out, col_in, y0, y1, radius, width)
        if len(tiles) != len(TILES):
            raise SystemExit("FAIL tiles: %s shows %d tiles, expected %d" % (name, len(tiles), len(TILES)))
        shots[name] = (pic, tiles)
    return shots


def tile_of(shots, photo, name):
    pic, tiles = shots[photo]
    return pic, tiles[TILES[name]]


def check_shapes(shots, rep):
    for photo in PHOTOS:
        for name in SHAPE_TILES:
            pic, tile = tile_of(shots, photo, name)
            outside, hole = m.corner_violations(pic, tile)
            if outside:
                rep.fail("corner-ink", "%s/%s: %d pixels outside the arc of the tile" % (photo, name, outside))
            if hole:
                rep.fail("corner-hole", "%s/%s: %d ground pixels inside the arc of the tile" % (photo, name, hole))


def body_delta(shots, scale, photo_a, name_a, photo_b, name_b):
    pic_a, t_a = tile_of(shots, photo_a, name_a)
    pic_b, t_b = tile_of(shots, photo_b, name_b)
    return [x - y for x, y in zip(m.body_colour(pic_a, t_a, scale), m.body_colour(pic_b, t_b, scale))]


def check_hover_press(shots, scale, sign, rep):
    hover = sign * m.luma(body_delta(shots, scale, "hover", "memory", "rest", "memory"))
    press = sign * m.luma(body_delta(shots, scale, "pressed", "network", "rest", "network"))
    selhover = sign * m.luma(body_delta(shots, scale, "selhover", "cpu", "rest", "cpu"))
    rep.info("luma change (towards the text colour): hover %.1f, pressed %.1f, selected+hover %.1f" % (hover, press, selhover))
    if not HOVER_DELTA[0] <= hover <= HOVER_DELTA[1]:
        rep.fail("hover-brightness", "hover changes the body by %.1f, wanted %s" % (hover, HOVER_DELTA))
    if press < hover + PRESS_EXTRA:
        rep.fail("pressed-brightness", "pressed %.1f is not stronger than hover %.1f" % (press, hover))
    if selhover < HOVER_DELTA[0]:
        rep.fail("hover-brightness", "a selected tile does not react to hover (%.1f)" % selhover)
    pic, tile = tile_of(shots, "hover", "memory")
    if max(m.ring_thickness(pic, tile).values()) != 0:
        rep.fail("hover-accent", "a hovered tile shows accent pixels on its rim")


def check_rim(pic, tile, scale, label, rep, claim):
    sides = m.ring_thickness(pic, tile)
    thick = sides["top"]
    limit = math.ceil(scale) + 1
    if len(set(sides.values())) != 1 or not 1 <= thick <= limit * 2:
        rep.fail(claim, "%s: rim thickness differs per side or is out of range %s" % (label, sides))
        return
    low, high = m.ring_corner_range(pic, tile)
    if low < -(thick + 1.0) or high > 1.0:
        rep.fail(claim, "%s: corner rim leaves the arc band (%.1f..%.1f px, thickness %d)" % (label, low, high, thick))
    blend = m.rim_width(pic, tile, scale)
    if blend > thick + 1:
        rep.fail("double-edge", "%s: %d blend pixels across the rim (thickness %d)" % (label, blend, thick))


def check_selected(shots, scale, rep):
    delta = body_delta(shots, scale, "rest2", "network", "rest", "network")
    tint = delta[0] - delta[1]
    rep.info("selected body: R-G gain %.1f, luma change %.1f" % (tint, m.luma(delta)))
    if not SELECT_TINT[0] <= tint <= SELECT_TINT[1]:
        rep.fail("selected-tint", "R-G gain %.1f of the selected body, wanted %s" % (tint, SELECT_TINT))
    if abs(m.luma(delta)) > SELECT_LUMA_MAX:
        rep.fail("selected-tint", "selected body luma changes by %.1f" % m.luma(delta))
    pic, tile = tile_of(shots, "rest2", "network")
    check_rim(pic, tile, scale, "selected", rep, "selected-rim")


def check_focus(shots, scale, rep):
    pic, tile = tile_of(shots, "focus", "gpu")
    sides = m.ring_thickness(pic, tile)
    if min(sides.values()) < 1:
        rep.fail("focus-ring", "no focus ring on every side of the focused tile %s" % sides)
        return
    check_rim(pic, tile, scale, "focus", rep, "focus-ring")


def run(directory, scale, mode, radius, width, col_out, col_in, y0, y1):
    rep = Report()
    shots = load(directory, radius, width, col_out, col_in, y0, y1)
    sign = 1 if mode == "dark" else -1
    check_shapes(shots, rep)
    check_hover_press(shots, scale, sign, rep)
    check_selected(shots, scale, rep)
    check_focus(shots, scale, rep)
    for line in rep.infos + rep.failures:
        print(line)
    return 1 if rep.failures else 0


def main():
    if sys.argv[1:] == ["--selftest"]:
        import selftest
        return selftest.run()
    d, scale, mode, radius, width, col_out, col_in, y0, y1 = sys.argv[1:10]
    return run(d, float(scale), mode, int(radius), int(width), int(col_out), int(col_in), int(y0), int(y1))


if __name__ == "__main__":
    sys.exit(main())
