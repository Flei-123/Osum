#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Corner ink check: nothing may be painted outside the rounded shape of an element.

usage: check.py <picture.ppm> <x0,y0,x1,y1 region> <panel_radius_px> <field_radius_px> [<min_boxes>]
Boxes are found from the picture inside the region: a top edge is a horizontal run of one colour (>= MIN_RUN_PX) whose row
above is one uniform colour (the ground) and whose row below is not. The run starts where the corner arc ends, so the box
corner lies one radius further out. Four or more runs of one length on one row are the task manager's KPI tiles (panel
radius); the widest run is the process table (field radius). In the corner square every pixel farther than radius + ARC_SLACK_PX from the arc centre must show the ground colour:
a generic plate or ring with a smaller radius under the custom plate leaves its colour exactly there.
Exit status 1 on any violation or when fewer than <min_boxes> boxes were measured.
"""
import sys

MIN_RUN_PX = 40
MIN_TILES_PER_ROW = 4
ARC_SLACK_PX = 2.5        # anti-aliasing tail of the arc stroke (up to ~1.5 px past the nominal radius)
FILL_DIFF_MIN = 3         # the fill under a top edge may be only a few levels off the ground (light theme)
CHANNEL_TOL = 6           # ground gradient / dither / faint anti-aliasing


def read_ppm(path):
    data = open(path, "rb").read()
    fields, at = [], 2
    while len(fields) < 3:
        while data[at:at + 1].isspace():
            at += 1
        start = at
        while not data[at:at + 1].isspace():
            at += 1
        fields.append(int(data[start:at]))
    return fields[0], fields[1], data[at + 1:]


class Pic:
    def __init__(self, path):
        self.w, self.h, self.px = read_ppm(path)

    def at(self, x, y):
        i = (y * self.w + x) * 3
        return tuple(self.px[i:i + 3])


def close(a, b, tol=CHANNEL_TOL):
    return all(abs(p - q) <= tol for p, q in zip(a, b))


def top_edge_runs(pic, roi):
    """Yield (y, x0, x1, ground) for every horizontal one-colour run inside `roi` that is the TOP edge of a box:
    the ground (pixel at the region's top-left) above, something else (the fill) below."""
    rx0, ry0, rx1, ry1 = roi
    bg = pic.at(rx0, ry0)
    for y in range(max(ry0, 2), min(ry1, pic.h - 2)):
        x = rx0
        while x <= rx1:
            colour = pic.at(x, y)
            x1 = x
            while x1 + 1 <= rx1 and pic.at(x1 + 1, y) == colour:
                x1 += 1
            mid = (x + x1) // 2
            if x1 - x + 1 >= MIN_RUN_PX and not close(bg, colour) and not close(pic.at(mid, y + 1), bg, FILL_DIFF_MIN - 1) and all(
                    close(pic.at(i, y - 1), bg) for i in range(x, x1 + 1)):
                yield y, x, x1, bg
            x = x1 + 1


def side_edge(pic, y, x_start, step, colour, reach):
    """x of the side border: walk outwards from the top-edge run on a row below the corner arc."""
    x = x_start
    for _ in range(reach):
        if pic.at(x, y) == colour:
            return x
        x += step
    return x_start


def corner_violations(pic, left, top, radius, ground, towards_right):
    """Pixels of the corner square that lie outside the arc but are not the ground colour."""
    bad = 0
    cx = left + radius if towards_right else left - radius
    for dy in range(radius + 1):
        for dx in range(radius + 1):
            x = left + dx if towards_right else left - dx
            y = top + dy
            if ((x - cx) ** 2 + (y - (top + radius)) ** 2) ** 0.5 <= radius + ARC_SLACK_PX:
                continue
            if 0 <= x < pic.w and not close(pic.at(x, y), ground):
                bad += 1
    return bad


def measured_boxes(pic, roi, panel_r, field_r):
    """The KPI tiles (>= 4 runs of one length on one row, panel radius) and the widest box (the table, field radius)."""
    runs = list(top_edge_runs(pic, roi))
    by_row = {}
    for run in runs:
        by_row.setdefault((run[0], run[2] - run[1]), []).append(run)
    boxes = []
    for group in by_row.values():
        if len(group) >= MIN_TILES_PER_ROW:
            boxes += [(r, panel_r) for r in group]
    if runs:
        boxes.append((max(runs, key=lambda r: r[2] - r[1]), field_r))
    return boxes


def main():
    pic = Pic(sys.argv[1])
    roi = tuple(int(v) for v in sys.argv[2].split(","))
    panel_r, field_r = int(sys.argv[3]), int(sys.argv[4])
    min_boxes = int(sys.argv[5]) if len(sys.argv) > 5 else 5
    boxes = measured_boxes(pic, roi, panel_r, field_r)
    bad_boxes = 0
    for (y, x0, x1, ground), radius in boxes:
        edge = pic.at(x0, y)
        row = y + radius + 2
        left = side_edge(pic, row, x0, -1, edge, radius + 2)
        right = side_edge(pic, row, x1, 1, edge, radius + 2)
        left_bad = corner_violations(pic, left, y, radius, ground, True)
        right_bad = corner_violations(pic, right, y, radius, ground, False)
        if left_bad + right_bad:
            bad_boxes += 1
            print("FAIL box top=%d x=%d..%d r=%d ink outside the shape: left=%d right=%d" % (
                y, x0, x1, radius, left_bad, right_bad))
    print("INFO boxes=%d bad=%d" % (len(boxes), bad_boxes))
    if bad_boxes or len(boxes) < min_boxes:
        sys.exit(1)


main()
