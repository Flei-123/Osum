#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pixel measurements of one interactive surface (a task manager tile) in a screenshot.

A `Tile` is a box found in a picture; the metrics answer the gate's questions: does the corner follow the ideal arc, how bright
is the body, how many pixels does the rim span, where is the focus ring.
"""
import math

GROUND_TOL = 6            # ground gradient / dither / faint anti-aliasing
ARC_SLACK_PX = 1.0        # a pixel centre of the anti-aliased arc stroke lies up to ~0.5 px past the nominal radius
ACCENT_RED_MIN = 40       # R - G of a pixel that belongs to the accent (d64045 family) rather than to grey chrome


class Pic:
    def __init__(self, path):
        data = open(path, "rb").read()
        fields, at = [], 2
        while len(fields) < 3:
            while data[at:at + 1].isspace():
                at += 1
            start = at
            while not data[at:at + 1].isspace():
                at += 1
            fields.append(int(data[start:at]))
        self.w, self.h, self.px = fields[0], fields[1], data[at + 1:]

    def at(self, x, y):
        i = (y * self.w + x) * 3
        return tuple(self.px[i:i + 3])


def close(a, b, tol=GROUND_TOL):
    return all(abs(p - q) <= tol for p, q in zip(a, b))


def luma(c):
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def reddish(c):
    return c[0] - c[1] >= ACCENT_RED_MIN


class Tile:
    """Box of one tile: pixels x0..x1 and y0..y1 INCLUDING the rim; `radius` in pixels; `ground` outside the tile."""

    def __init__(self, x0, y0, x1, y1, radius, ground):
        self.x0, self.y0, self.x1, self.y1, self.radius, self.ground = x0, y0, x1, y1, radius, ground

    def corners(self):
        """(corner name, arc centre x, arc centre y, sx, sy) with sx/sy pointing from the centre to the box corner."""
        r = self.radius
        return [("tl", self.x0 + r, self.y0 + r, -1, -1), ("tr", self.x1 + 1 - r, self.y0 + r, 1, -1),
                ("bl", self.x0 + r, self.y1 + 1 - r, -1, 1), ("br", self.x1 + 1 - r, self.y1 + 1 - r, 1, 1)]


def find_tiles(pic, col_x_out, col_x_in, y_from, y_to, radius, width):
    """Tiles of one column: `col_x_in` is a pixel column inside the tiles beside their rim (no text there), `col_x_out` one in
    the ground just left of them. Rows that differ from the ground at `col_x_in` form a run per tile. The tile node has a
    fixed `width` (the light theme's sparkline is as pale as the ground, so the right edge cannot be scanned for)."""
    ground = pic.at(col_x_out, (y_from + y_to) // 2)
    runs, start = [], None
    for y in range(y_from, y_to):
        inside = not close(pic.at(col_x_in, y), ground)
        if inside and start is None:
            start = y
        if not inside and start is not None:
            runs.append((start, y - 1))
            start = None
    tiles = []
    for y0, y1 in runs:
        mid = (y0 + y1) // 2
        x0 = col_x_out
        while close(pic.at(x0, mid), ground):
            x0 += 1
        tiles.append(Tile(x0, y0, x0 + width - 1, y1, radius, ground))
    return tiles


def corner_violations(pic, t):
    """Pixels that break the ideal arc: ink outside it (not the ground) or ground deeper inside it. Returns (outside, hole)."""
    outside = hole = 0
    for _, cx, cy, sx, sy in t.corners():
        for dy in range(t.radius + 3):
            for dx in range(t.radius + 3):
                px = cx + dx if sx > 0 else cx - 1 - dx
                py = cy + dy if sy > 0 else cy - 1 - dy
                if not (t.x0 - 2 <= px <= t.x1 + 2 and t.y0 - 2 <= py <= t.y1 + 2):
                    continue
                dist = math.hypot(px + 0.5 - cx, py + 0.5 - cy)
                is_ground = close(pic.at(px, py), t.ground)
                if dist > t.radius + ARC_SLACK_PX and dx < t.radius + 2 and dy < t.radius + 2 and not is_ground:
                    outside += 1
                elif dist < t.radius - ARC_SLACK_PX - 0.5 and is_ground:
                    hole += 1
    return outside, hole


def body_colour(pic, t, scale):
    """Mean colour of a text-free strip inside the tile (left of the content, between the arcs)."""
    xs = range(t.x0 + int(4 * scale), t.x0 + int(9 * scale))
    ys = range(t.y0 + t.radius, t.y1 + 1 - t.radius)
    cells = [pic.at(x, y) for x in xs for y in ys]
    return tuple(sum(c[i] for c in cells) / len(cells) for i in range(3))


def rim_width(pic, t, scale):
    """Pixels between the ground and the body along the tile's middle row that are neither (the rim and its blends)."""
    body = body_colour(pic, t, scale)
    mid = (t.y0 + t.y1) // 2
    count = 0
    for x in range(t.x0 - 1, t.x0 + int(9 * scale)):
        c = pic.at(x, mid)
        if not close(c, t.ground) and not close(c, tuple(int(v) for v in body), 3):
            count += 1
    return count


def ring_thickness(pic, t):
    """Reddish pixels counted inward from the middle of each side of the box: {side: count}. The accent rim of a selected tile
    and the focus ring both sit on the box edge, so every side must agree."""
    mx, my = (t.x0 + t.x1) // 2, (t.y0 + t.y1) // 2
    probes = {"top": (mx, t.y0, 0, 1), "bottom": (mx, t.y1, 0, -1), "left": (t.x0, my, 1, 0), "right": (t.x1, my, -1, 0)}
    out = {}
    for name, (x, y, dx, dy) in probes.items():
        k = 0
        while k < 12 and reddish(pic.at(x + dx * k, y + dy * k)):
            k += 1
        out[name] = k
    return out


def ring_corner_range(pic, t):
    """(min, max) over the reddish pixels of the top-left corner square of (distance from the arc centre - radius)."""
    _, cx, cy, _, _ = t.corners()[0]
    spread = [math.hypot(px + 0.5 - cx, py + 0.5 - cy) - t.radius
              for py in range(t.y0, t.y0 + t.radius) for px in range(t.x0, t.x0 + t.radius) if reddish(pic.at(px, py))]
    return (min(spread), max(spread)) if spread else (0.0, 0.0)
