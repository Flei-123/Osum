#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import io
import re

MEASURE_SIZE = 288
INK_ALPHA = 64
CORNER_FRACTION = 0.2
ROUND_CORNER_INK = 0.15
SQUARE_ASPECT_MIN = 0.8
SQUARE_ASPECT_MAX = 1.25
LONG_SIDE_CAP = 66
CLASS_AREA = {"round": 62 * 62, "square": 56 * 56, "wide": 62 * 50, "tall": 62 * 50}
CANVAS = 72

ROOT_TAG = re.compile(r"<svg\b[^>]*>")
VIEWBOX = re.compile(r'\sviewBox\s*=\s*"([^"]*)"')
SIZE_ATTR = re.compile(r'\s(width|height)\s*=\s*"([0-9.]+)')


def ink_box(alpha, size):
    px = alpha.load()
    xs = [x for x in range(size) for y in range(size) if px[x, y] >= INK_ALPHA]
    ys = [y for x in range(size) for y in range(size) if px[x, y] >= INK_ALPHA]
    if not xs:
        return None
    return min(xs), min(ys), max(xs) + 1, max(ys) + 1


def corner_ink(alpha, box):
    px = alpha.load()
    x0, y0, x1, y1 = box
    cw = max(1, round((x1 - x0) * CORNER_FRACTION))
    ch = max(1, round((y1 - y0) * CORNER_FRACTION))
    total = ink = 0
    for ox, oy in ((x0, y0), (x1 - cw, y0), (x0, y1 - ch), (x1 - cw, y1 - ch)):
        for y in range(oy, oy + ch):
            for x in range(ox, ox + cw):
                total += 1
                ink += px[x, y] >= INK_ALPHA
    return ink / total


def form_class(width, height, corners):
    aspect = width / height
    if SQUARE_ASPECT_MIN <= aspect <= SQUARE_ASPECT_MAX:
        return "round" if corners < ROUND_CORNER_INK else "square"
    return "wide" if aspect > 1 else "tall"


def target_scale(cls, width, height):
    by_area = (CLASS_AREA[cls] / (width * height)) ** 0.5
    return min(by_area, LONG_SIDE_CAP / max(width, height))


def root_view(svg_text):
    tag = ROOT_TAG.search(svg_text).group(0)
    found = VIEWBOX.search(tag)
    if found:
        vx, vy, vw, vh = (float(v) for v in re.split(r"[\s,]+", found.group(1).strip()))
        return vx, vy, vw, vh
    dims = dict((k, float(v)) for k, v in SIZE_ATTR.findall(tag))
    return 0.0, 0.0, dims.get("width", CANVAS), dims.get("height", CANVAS)


def with_view(svg_text, box):
    tag = ROOT_TAG.search(svg_text).group(0)
    view = ' viewBox="%.3f %.3f %.3f %.3f"' % box
    if VIEWBOX.search(tag):
        fixed = VIEWBOX.sub(view, tag, count=1)
    else:
        fixed = tag[:-1] + view + ">"
    return svg_text.replace(tag, fixed, 1)


def measure(svg_text):
    import cairosvg
    from PIL import Image
    png = cairosvg.svg2png(bytestring=svg_text.encode("utf-8"), output_width=MEASURE_SIZE, output_height=MEASURE_SIZE)
    alpha = Image.open(io.BytesIO(png)).convert("RGBA").getchannel("A")
    box = ink_box(alpha, MEASURE_SIZE)
    return box, (corner_ink(alpha, box) if box else 0.0)


def normalize(svg_text):
    box, corners = measure(svg_text)
    if box is None:
        return svg_text, None
    x0, y0, x1, y1 = box
    px_w, px_h = x1 - x0, y1 - y0
    cls = form_class(px_w, px_h, corners)
    vx, vy, vw, vh = root_view(svg_text)
    side = max(vw, vh)
    ex, ey = vx - (side - vw) / 2, vy - (side - vh) / 2
    unit = side / MEASURE_SIZE
    cx = ex + (x0 + x1) / 2 * unit
    cy = ey + (y0 + y1) / 2 * unit
    scale = target_scale(cls, px_w * CANVAS / MEASURE_SIZE, px_h * CANVAS / MEASURE_SIZE)
    new_side = side / scale
    out = with_view(svg_text, (cx - new_side / 2, cy - new_side / 2, new_side, new_side))
    return out, cls
