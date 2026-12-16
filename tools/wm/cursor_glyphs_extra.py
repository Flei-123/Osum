# SPDX-License-Identifier: GPL-2.0-only
# Outlines of the pointer shapes added after the first twelve (24 x 24 design grid, same
# format as tools/wm/cursor2.py). Kept apart so cursor2.py stays the owner of the base set.

# Thin plus over the whole grid: the CSS `crosshair` (COPY is the short, thick plus).
CROSSHAIR = [(11.2, 1.5), (12.8, 1.5), (12.8, 11.2), (22.5, 11.2), (22.5, 12.8), (12.8, 12.8),
             (12.8, 22.5), (11.2, 22.5), (11.2, 12.8), (1.5, 12.8), (1.5, 11.2), (11.2, 11.2)]

# Open hand: four fingers (0.8 unit gaps survive the 24 px outline), thumb to the left.
GRAB = [(3.8, 10.5), (5.3, 9.8), (7.5, 12.5), (7.5, 5.8), (8.0, 5.3), (9.0, 5.3), (9.5, 5.8),
        (9.5, 9.0), (10.3, 9.0), (10.3, 3.5), (10.8, 3.0), (11.8, 3.0), (12.3, 3.5), (12.3, 9.0),
        (13.1, 9.0), (13.1, 4.0), (13.6, 3.5), (14.6, 3.5), (15.1, 4.0), (15.1, 9.0),
        (15.9, 9.0), (15.9, 6.3), (16.4, 5.8), (17.4, 5.8), (17.9, 6.3), (17.9, 16.5),
        (17.0, 19.5), (15.0, 21.5), (10.5, 21.5), (7.5, 18.0), (4.8, 13.5), (3.8, 12.0)]

# Closed hand: four knuckles in a row, thumb folded on the left.
GRABBING = [(5.0, 11.5), (6.2, 10.5), (7.0, 9.6), (7.5, 9.0), (8.9, 9.0), (9.4, 9.6), (9.7, 9.6),
            (10.2, 8.6), (11.6, 8.6), (12.1, 9.6), (12.4, 9.6), (12.9, 8.6), (14.3, 8.6),
            (14.8, 9.6), (15.1, 9.6), (15.6, 9.0), (17.0, 9.0), (17.5, 9.6), (17.8, 15.5),
            (17.0, 19.5), (15.0, 21.0), (10.5, 21.0), (7.5, 18.0), (5.0, 14.5)]


def _help():
    import math
    # Arrow (scaled to 70 %) next to a question mark, all ONE polygon: a shape holds a single outline,
    # so the pieces hang together by zero-width slits (the same two edges walked in both directions).
    arrow = [(2.0, 2.0), (2.0, 19.0), (6.2, 15.0), (8.9, 21.4), (11.6, 20.2), (8.9, 14.0), (13.6, 14.0)]
    arrow = [(2.0 + (x - 2.0) * 0.7, 2.0 + (y - 2.0) * 0.7) for (x, y) in arrow]
    cx, cy, radius, half = 16.8, 11.0, 3.6, 1.0
    centre = [(cx + radius * math.cos(math.radians(a)), cy + radius * math.sin(math.radians(a)))
              for a in range(190, 400, 15)]
    centre += [(16.8, 15.0)]
    outer, inner = [], []
    for i, (x, y) in enumerate(centre):
        px, py = centre[max(i - 1, 0)]
        nx, ny = centre[min(i + 1, len(centre) - 1)]
        dx, dy = nx - px, ny - py
        norm = math.hypot(dx, dy)
        ox, oy = dy / norm * half, -dx / norm * half
        outer.append((x + ox, y + oy))
        inner.append((x - ox, y - oy))
    stem_end = [(17.8, 16.8), (16.8, 16.8)]
    dot = [(16.8, 19.4), (17.8, 19.4), (17.8, 21.4), (15.8, 21.4), (15.8, 19.4), (16.8, 19.4)]
    stem_back = [(16.8, 16.8), (15.8, 16.8)]
    # Walk: hook outside edge, stem end, slit down, dot, slit up, hook inside edge.
    question = outer[:-1] + [(outer[-1][0], 16.8)] + stem_end[1:] + dot + stem_back + \
        [(inner[-1][0], 16.8)] + list(reversed(inner[:-1]))
    # The arrow and the question mark are joined by one more slit (tail tip -> start of the hook).
    start = question[0]
    return arrow + question + [start, arrow[-1]]


HELP = _help()
