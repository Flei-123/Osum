#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pixel measures of a FLAT surface (a sidebar entry, a text field): no body at rest, so every state is judged against the
`rest` picture of the same window instead of against a ground colour."""
import math

import measure as m

CHANGE_TOL = 4            # channel difference that counts as "this pixel changed" (dither / anti-aliasing noise is below)
ARC_SLACK_PX = 1.0        # an anti-aliased arc pixel centre lies up to ~0.5 px past the nominal radius
EDGE_MARGIN_PX = 2        # pixels this far beyond the box are checked for ink that sticks out


class Box:
    """Screen box x0..x1 / y0..y1 (inclusive) with its corner radius in pixels."""

    def __init__(self, x, y, w, h, radius):
        self.x0, self.y0, self.x1, self.y1, self.radius = x, y, x + w - 1, y + h - 1, radius

    def arc_distance(self, px, py):
        """Distance of a pixel centre from the ideal rounded outline: > 0 outside, < 0 inside (-radius deep inside)."""
        r = self.radius
        cx = min(max(px + 0.5, self.x0 + r), self.x1 + 1 - r)
        cy = min(max(py + 0.5, self.y0 + r), self.y1 + 1 - r)
        return math.hypot(px + 0.5 - cx, py + 0.5 - cy) - r

    def corner_cells(self):
        """Pixels of the four corner squares (radius + 3 px), inside the box grown by the margin."""
        span = self.radius + 3
        for x0, x1, y0, y1 in ((self.x0, self.x0 + span, self.y0, self.y0 + span), (self.x1 - span, self.x1, self.y0, self.y0 + span),
                               (self.x0, self.x0 + span, self.y1 - span, self.y1), (self.x1 - span, self.x1, self.y1 - span, self.y1)):
            for py in range(y0 - EDGE_MARGIN_PX, y1 + EDGE_MARGIN_PX + 1):
                for px in range(x0 - EDGE_MARGIN_PX, x1 + EDGE_MARGIN_PX + 1):
                    yield px, py


def changed(pic, rest, px, py):
    return not m.close(pic.at(px, py), rest.at(px, py), CHANGE_TOL)


def shape_violations(pic, rest, box):
    """(ink, hole): changed pixels clearly outside the ideal outline (also along the edges), and unchanged pixels clearly
    inside it at the corners. A state that keeps the shape has neither."""
    ink = hole = 0
    seen = set()
    for px, py in box.corner_cells():
        if (px, py) in seen:
            continue
        seen.add((px, py))
        d = box.arc_distance(px, py)
        if d > ARC_SLACK_PX and changed(pic, rest, px, py):
            ink += 1
        elif d < -ARC_SLACK_PX - 0.5 and not changed(pic, rest, px, py):
            hole += 1
    return ink, hole


def edge_ink(pic, rest, box):
    """Changed pixels in the margin outside the box along the four edges (a focus ring or rim that sticks out)."""
    count = 0
    for k in range(EDGE_MARGIN_PX):
        for x in range(box.x0 + box.radius, box.x1 - box.radius + 1):
            count += changed(pic, rest, x, box.y0 - 1 - k) + changed(pic, rest, x, box.y1 + 1 + k)
        for y in range(box.y0 + box.radius, box.y1 - box.radius + 1):
            count += changed(pic, rest, box.x0 - 1 - k, y) + changed(pic, rest, box.x1 + 1 + k, y)
    return count


def body_sample(pic, box, scale):
    """Mean colour of a text-free strip at the right end of the box (sidebar entries keep icon and label left)."""
    xs = range(box.x1 - int(14 * scale), box.x1 - int(6 * scale))
    mid = (box.y0 + box.y1) // 2
    cells = [pic.at(x, y) for x in xs for y in range(mid - 2, mid + 3)]
    return tuple(sum(c[i] for c in cells) / len(cells) for i in range(3))


def accent_cells(pic, rest, box):
    """Reddish pixels of the box region that were not reddish at rest (the accent rim or line that a state adds)."""
    return [(px, py) for py in range(box.y0 - EDGE_MARGIN_PX, box.y1 + EDGE_MARGIN_PX + 1)
            for px in range(box.x0 - EDGE_MARGIN_PX, box.x1 + EDGE_MARGIN_PX + 1)
            if m.reddish(pic.at(px, py)) and not m.reddish(rest.at(px, py))]
