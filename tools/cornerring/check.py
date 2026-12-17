#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Corner ring check on the pictures of tools/cornerring/scene.txt (1280x800, scale 1, dark, accent d64045).

usage: check.py <dir with 00-terminal.ppm, 02-hover.ppm, 03-focus.ppm> | --selftest
Claims: (1) the window rim keeps its width along the corner arcs, (2) the four corners of the window are mirror images,
(3) the focused card carries its accent ring all the way round (edges and corners), (4) the hover shows no pixel
outside the card's arc, (5) no corner pixel of the card has a foreign colour.
"""
import math
import os
import sys

WIN = (60, 40, 762, 515)        # outer rect of the terminal window: x, y, w, h
CARD = (892, 54, 360, 90)       # first notification card
RADIUS = 8
ACCENT = (214, 64, 69)
RIM_TOL = 0.45                  # rim ink along an arc may differ this much (relative) from the straight edge
MIRROR_TOL = 14                 # per channel, corner tiles mirrored left/right
OUTSIDE_TOL = 8                 # per channel, ground pixels outside the card arc
FOREIGN_TOL = 16                # distance from the nearest blend line of two palette colours


def read_ppm(path):
    with open(path, "rb") as f:
        data = f.read()
    parts = data.split(None, 4)
    width, height = int(parts[1]), int(parts[2])
    body = data[len(data) - width * height * 3:]
    return width, height, body


class Picture:
    def __init__(self, path):
        self.w, self.h, self.body = read_ppm(path)

    def at(self, x, y):
        i = (y * self.w + x) * 3
        return (self.body[i], self.body[i + 1], self.body[i + 2])


def luma(p):
    return (p[0] * 299 + p[1] * 587 + p[2] * 114) / 1000.0


def chan_diff(a, b):
    return max(abs(a[0] - b[0]), abs(a[1] - b[1]), abs(a[2] - b[2]))


def bilinear(pic, fx, fy, ink):
    x0, y0 = int(math.floor(fx)), int(math.floor(fy))
    tx, ty = fx - x0, fy - y0
    v = 0.0
    for dx, dy, wgt in ((0, 0, (1 - tx) * (1 - ty)), (1, 0, tx * (1 - ty)), (0, 1, (1 - tx) * ty), (1, 1, tx * ty)):
        v += wgt * ink(pic.at(x0 + dx, y0 + dy))
    return v


def rim_profile(pic, x, y, w, h):
    """Rim ink summed across the rim: straight bottom edge and radial lines through the bottom-right arc."""
    ground = luma(pic.at(x + w + 4, y + h // 2))
    inside = luma(pic.at(x + w - 6, y + h // 2))
    floor = max(ground, inside)

    def ink(p):
        return max(0.0, luma(p) - floor)

    edge = sum(ink(pic.at(x + w // 2, y + h - 1 + d)) for d in range(-3, 3))
    cx, cy = x + w - RADIUS, y + h - RADIUS
    radial = []
    for deg in range(10, 90, 10):
        a = math.radians(deg)
        total = 0.0
        step = 0.25
        s = RADIUS - 3.0
        while s <= RADIUS + 2.0:
            total += bilinear(pic, cx + s * math.cos(a), cy + s * math.sin(a), ink) * step
            s += step
        radial.append((deg, total))
    return edge, radial


def check_rim(claim, pic):
    edge, radial = rim_profile(pic, *WIN)
    worst = max(abs(t - edge) / edge for _, t in radial) if edge > 0 else 9.9
    claim("window rim keeps its width along the bottom-right arc (worst deviation %.0f%%, limit %.0f%%)"
          % (worst * 100, RIM_TOL * 100), worst <= RIM_TOL)


def corner_tile(pic, cx, cy, flip_x, flip_y, size=RADIUS + 3):
    tile = []
    for j in range(size):
        row = []
        for i in range(size):
            row.append(pic.at(cx + (-i - 1 if flip_x else i), cy + (-j - 1 if flip_y else j)))
        tile.append(row)
    return tile


def check_mirror(claim, pic):
    x, y, w, h = WIN
    pairs = (("top", y, False), ("bottom", y + h, True))
    for name, cy, flip_y in pairs:
        left = corner_tile(pic, x, cy, False, flip_y, RADIUS)  # the tab strip starts one radius in
        right = corner_tile(pic, x + w, cy, True, flip_y, RADIUS)
        worst = max(chan_diff(left[j][i], right[j][i]) for j in range(len(left)) for i in range(len(left)))
        claim("window %s corners are mirror images (worst %d levels, limit %d)" % (name, worst, MIRROR_TOL),
              worst <= MIRROR_TOL)


def accent_ink(p):
    return max(0, p[0] - max(p[1], p[2]) - 20)


def check_focus(claim, pic):
    x, y, w, h = CARD
    mids = ((x + w // 2, y + 1), (x + w // 2, y + h - 2), (x + 1, y + h // 2), (x + w - 2, y + h // 2))
    present = all(accent_ink(pic.at(px, py)) > 60 for px, py in mids)
    claim("focused card: accent ring on all four straight edges", present)
    tiles = []
    for cx, cy, fx, fy in ((x, y, False, False), (x + w, y, True, False), (x, y + h, False, True), (x + w, y + h, True, True)):
        tile = corner_tile(pic, cx, cy, fx, fy)
        tiles.append([[accent_ink(p) for p in row] for row in tile])
    worst = max(abs(tiles[0][j][i] - t[j][i]) for t in tiles[1:] for j in range(len(t)) for i in range(len(t)))
    claim("focused card: accent ring identical in all four corners (worst %d, limit %d)" % (worst, MIRROR_TOL), worst <= MIRROR_TOL)


def outside_arc(i, j, radius):
    """Pixel (i, j) counted from the card corner is clearly outside the quarter circle of `radius`."""
    dx = radius - (i + 0.5)
    dy = radius - (j + 0.5)
    return dx > 0 and dy > 0 and math.hypot(dx, dy) > radius + 0.75


def check_outside(claim, pic, name):
    x, y, w, h = CARD
    ground = pic.at(x - 6, y + h // 2)
    worst = 0
    for cx, cy, fx, fy in ((x, y, False, False), (x + w, y, True, False), (x, y + h, False, True), (x + w, y + h, True, True)):
        tile = corner_tile(pic, cx, cy, fx, fy, RADIUS)
        for j in range(RADIUS):
            for i in range(RADIUS):
                if outside_arc(i, j, RADIUS):
                    worst = max(worst, chan_diff(tile[j][i], ground))
    claim("%s card: no pixel outside the corner arc (worst %d levels, limit %d)" % (name, worst, OUTSIDE_TOL),
          worst <= OUTSIDE_TOL)


def seg_dist(p, a, b):
    ab = [b[k] - a[k] for k in range(3)]
    ap = [p[k] - a[k] for k in range(3)]
    den = sum(v * v for v in ab)
    t = 0.0 if den == 0 else max(0.0, min(1.0, sum(ap[k] * ab[k] for k in range(3)) / den))
    return math.sqrt(sum((ap[k] - t * ab[k]) ** 2 for k in range(3)))


def check_colours(claim, pic):
    x, y, w, h = CARD
    palette = [pic.at(x - 6, y + h // 2), pic.at(x + w // 2, y + h // 2), pic.at(x + w // 2, y + 1), ACCENT]
    worst = 0.0
    for cx, cy, fx, fy in ((x, y, False, False), (x + w, y, True, False), (x, y + h, False, True), (x + w, y + h, True, True)):
        for row in corner_tile(pic, cx, cy, fx, fy):
            for p in row:
                near = min(seg_dist(p, palette[a], palette[b]) for a in range(4) for b in range(a, 4))
                worst = max(worst, near)
    claim("focused card corners: only blends of ground, fill, rim and accent (worst %.0f, limit %d)" % (worst, FOREIGN_TOL),
          worst <= FOREIGN_TOL)


def run(directory):
    ok = bad = 0

    def claim(name, cond):
        nonlocal ok, bad
        print("%s  %s" % ("OK  " if cond else "FAIL", name))
        if cond:
            ok += 1
        else:
            bad += 1

    term = Picture(os.path.join(directory, "00-terminal.ppm"))
    check_rim(claim, term)
    check_mirror(claim, term)
    hover = Picture(os.path.join(directory, "02-hover.ppm"))
    check_outside(claim, hover, "hovered")
    focus = Picture(os.path.join(directory, "03-focus.ppm"))
    check_focus(claim, focus)
    check_outside(claim, focus, "focused")
    check_colours(claim, focus)
    print("cornerring: %d ok, %d fail" % (ok, bad))
    return bad == 0


def inside_rrect(px, py, x, y, w, h, r):
    cx = min(max(px, x + r), x + w - r)
    cy = min(max(py, y + r), y + h - r)
    return x <= px <= x + w and y <= py <= y + h and math.hypot(px - cx, py - cy) <= r


class Synthetic(Picture):
    """A window rim drawn analytically: `aa` = ideal 1 px arc, else an arc twice as thick as the straight edges."""

    def __init__(self, aa):
        self.w, self.h, self.aa = 1280, 800, aa

    def at(self, x, y):
        wx, wy, ww, wh = WIN
        grid = 4
        rim = 0
        for j in range(grid):
            for i in range(grid):
                px, py = x + (i + 0.5) / grid, y + (j + 0.5) / grid
                in_corner = (px < wx + RADIUS or px > wx + ww - RADIUS) and (py < wy + RADIUS or py > wy + wh - RADIUS)
                thick = 2.0 if in_corner and not self.aa else 1.0
                outer = inside_rrect(px, py, wx, wy, ww, wh, RADIUS)
                inner = inside_rrect(px, py, wx + thick, wy + thick, ww - 2 * thick, wh - 2 * thick, RADIUS - thick)
                rim += 1 if outer and not inner else 0
        part = rim / float(grid * grid)
        ground = 8 if not inside_rrect(x + 0.5, y + 0.5, wx, wy, ww, wh, RADIUS) else 9
        v = int(ground + part * (63 - ground))
        return (v, v, v)


def selftest():
    verdicts = []
    for aa in (True, False):
        results = []
        check_rim(lambda name, cond: results.append(cond), Synthetic(aa))
        verdicts.append(results[0])
    good = verdicts == [True, False]
    print("%s  selftest: a 1 px arc passes, an arc twice as thick as the edge fails" % ("OK  " if good else "FAIL"))
    return good


def main():
    if len(sys.argv) != 2:
        sys.exit(2)
    if sys.argv[1] == "--selftest":
        sys.exit(0 if selftest() else 1)
    sys.exit(0 if run(sys.argv[1]) else 1)


main()
