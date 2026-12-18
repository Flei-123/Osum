#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pixel measures of a FLAT surface (a sidebar entry, a text field): no body at rest, so every state is judged against the
`rest2` picture of the same window instead of against a ground colour.

The corner is judged by COVERAGE, not by "changed or not": at the small radius of a sidebar entry (4 px) a square corner differs
from the round one by about one pixel, so a binary test cannot tell them apart. The measured coverage of a corner pixel is its
change divided by the full change of the state (the wash on a straight part of the entry); the expected one is the area share of
the ideal rounded rectangle inside that pixel. Their difference summed over the corner squares is the corner error.
"""
import math

import measure as m

CHANGE_TOL = 4            # channel difference that counts as "this pixel changed" (dither / anti-aliasing noise is below)
ARC_SLACK_PX = 1.0        # an anti-aliased arc pixel centre lies up to ~0.5 px past the nominal radius
EDGE_MARGIN_PX = 2        # pixels this far beyond the box are checked for ink that sticks out
SUBSAMPLES = 4            # per axis, for the expected coverage of one pixel
CURSOR_LEFT, CURSOR_UP, CURSOR_RIGHT, CURSOR_DOWN = 12, 6, 24, 32   # extent of the pointer sprite around its hot spot
CORNER_ERROR_RIM_MAX = 2.0   # summed coverage error of the accent rim at the right-hand corners (pixels)


class Box:
    """Screen box x0..x1 / y0..y1 (inclusive) with its corner radius in pixels."""

    def __init__(self, x, y, w, h, radius):
        self.x0, self.y0, self.x1, self.y1, self.radius = x, y, x + w - 1, y + h - 1, radius

    def inset(self, k):
        return Box(self.x0 + k, self.y0 + k, self.x1 - self.x0 + 1 - 2 * k, self.y1 - self.y0 + 1 - 2 * k, self.radius)

    def arc_distance(self, px, py):
        """Distance of a pixel centre from the ideal rounded outline: > 0 outside, < 0 inside (-radius deep inside)."""
        return self.distance_at(px + 0.5, py + 0.5)

    def distance_at(self, fx, fy):
        r = self.radius
        cx = min(max(fx, self.x0 + r), self.x1 + 1 - r)
        cy = min(max(fy, self.y0 + r), self.y1 + 1 - r)
        return math.hypot(fx - cx, fy - cy) - r

    def coverage(self, px, py):
        """Share of the pixel that lies inside the ideal rounded rectangle (supersampled)."""
        n = SUBSAMPLES
        hits = sum(1 for i in range(n) for j in range(n)
                   if self.distance_at(px + (i + 0.5) / n, py + (j + 0.5) / n) <= 0
                   and self.x0 <= px + (i + 0.5) / n <= self.x1 + 1 and self.y0 <= py + (j + 0.5) / n <= self.y1 + 1)
        return hits / (n * n)

    def corner_cells(self, extra=1, right_only=False):
        """Pixels of the corner squares (radius + extra px on every side of the rounded corner); `right_only` keeps the two
        right-hand corners (the left ones carry the accent bar of a selected sidebar entry)."""
        span = self.radius + extra
        corners = [(self.x1 + 1 - span, self.y0), (self.x1 + 1 - span, self.y1 + 1 - span)]
        if not right_only:
            corners += [(self.x0, self.y0), (self.x0, self.y1 + 1 - span)]
        for x0, y0 in corners:
            for py in range(y0 - extra, y0 + span + extra):
                for px in range(x0 - extra, x0 + span + extra):
                    yield px, py


def changed(pic, rest, px, py):
    return not m.close(pic.at(px, py), rest.at(px, py), CHANGE_TOL)


def luma_change(pic, rest, px, py, sign):
    return sign * (m.luma(pic.at(px, py)) - m.luma(rest.at(px, py)))


def corner_error(shape, signal, full, right_only=False, expected_of=None, skip=None):
    """(excess, deficit) summed over the corner squares: measured coverage = signal / full, expected = ideal coverage.
    `signal(px, py)` is the change of one pixel, `full` its value on a straight part of the shape; `skip(px, py)` leaves out pixels
    another layer covers (the accent rim of a selected entry lies over its hover wash)."""
    excess = deficit = 0.0
    seen = set()
    for px, py in shape.corner_cells(right_only=right_only):
        if (px, py) in seen or (skip and skip(px, py)):
            continue
        seen.add((px, py))
        measured = min(max(signal(px, py) / full, 0.0), 1.2)
        expected = (expected_of or shape.coverage)(px, py)
        excess += max(0.0, measured - expected)
        deficit += max(0.0, expected - measured)
    return excess, deficit


def cursor_box(box, scale):
    """Pixels the pointer sprite covers when it sits in the middle of `box` (the sprite grows with the UI scale)."""
    cx, cy = (box.x0 + box.x1) // 2, (box.y0 + box.y1) // 2
    return (cx - round(CURSOR_LEFT * scale), cy - round(CURSOR_UP * scale),
            cx + round(CURSOR_RIGHT * scale), cy + round(CURSOR_DOWN * scale))


def edge_ink(pic, rest, box, mask):
    """Changed pixels in the margin outside the box along the four edges (a focus ring or rim that sticks out); `mask` is the
    pointer sprite box, which is not part of the state."""
    mx0, my0, mx1, my1 = mask

    def hit(x, y):
        return not (mx0 <= x <= mx1 and my0 <= y <= my1) and changed(pic, rest, x, y)

    count = 0
    for k in range(EDGE_MARGIN_PX):
        for x in range(box.x0 + box.radius, box.x1 - box.radius + 1):
            count += hit(x, box.y0 - 1 - k) + hit(x, box.y1 + 1 + k)
        for y in range(box.y0 + box.radius, box.y1 - box.radius + 1):
            count += hit(box.x0 - 1 - k, y) + hit(box.x1 + 1 + k, y)
    return count


def body_sample(pic, box, scale):
    """Mean colour of a text-free strip at the right end of the box (sidebar entries keep icon and label left)."""
    xs = range(box.x1 - int(14 * scale), box.x1 - int(6 * scale))
    mid = (box.y0 + box.y1) // 2
    cells = [pic.at(x, y) for x in xs for y in range(mid - 2, mid + 3)]
    return tuple(sum(c[i] for c in cells) / len(cells) for i in range(3))


def accent_gain(pic, rest, px, py):
    """Added redness of one pixel (R - G), the signal of the accent rim and of the focus line."""
    a, b = pic.at(px, py), rest.at(px, py)
    return (a[0] - a[1]) - (b[0] - b[1])
