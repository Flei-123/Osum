# SPDX-License-Identifier: GPL-2.0-only
"""Checks the screenshot of tools/wayland/mixed.sh: mixedpix.py <ppm> <percent> <logical width> <logical height>.

The geometry constants are those of wlmixed.c, in logical units.
"""
import sys

MARGIN = 20
STAMP = 40
FRAME = (200, 50, 50)
STAMP_COLOUR = (50, 160, 50)
DARK = (16, 16, 96)
LIGHT = (240, 240, 160)
# Rounding of logical sizes to pixels.
SLACK = 1


def read_ppm(path):
    data = open(path, "rb").read()
    fields = data.split(None, 4)
    width, height = int(fields[1]), int(fields[2])
    return width, height, data[len(data) - width * height * 3:]


class Picture:
    def __init__(self, path):
        self.width, self.height, self.data = read_ppm(path)

    def at(self, x, y):
        k = (y * self.width + x) * 3
        return tuple(self.data[k:k + 3])

    def box(self, colours):
        """Bounding box (x0, y0, x1, y1) of all pixels with one of the colours."""
        xs, ys = [], []
        for y in range(self.height):
            row = [x for x in range(self.width) if self.at(x, y) in colours]
            if row:
                ys.append(y)
                xs += [row[0], row[-1]]
        if not ys:
            return None
        return min(xs), ys[0], max(xs) + 1, ys[-1] + 1


def main():
    percent, logical_w, logical_h = (int(v) for v in sys.argv[2:5])
    picture = Picture(sys.argv[1])
    problems = []

    def px(logical):
        return logical * percent / 100

    def expect(name, box, want):
        print(f"{name}: {box}, want {tuple(round(v, 1) for v in want)}")
        if box is None or any(abs(a - b) > SLACK for a, b in zip(box, want)):
            problems.append(name)

    frame = picture.box({FRAME})
    if frame is None:
        print("no frame on the screen")
        return 1
    x0, y0 = frame[:2]
    right, bottom = x0 + px(logical_w), y0 + px(logical_h)
    expect("frame", frame, (x0, y0, right, bottom))
    content = (x0 + px(MARGIN), y0 + px(MARGIN), right - px(MARGIN), bottom - px(MARGIN))
    expect("content", picture.box({DARK, LIGHT}), content)
    expect("stamp", picture.box({STAMP_COLOUR}), (content[0], content[1], content[0] + px(STAMP), content[1] + px(STAMP)))

    row = int(content[3]) - 5
    columns = [picture.at(x, row) for x in range(int(content[0]) + 4, int(content[2]) - 4)]
    if any(c not in (DARK, LIGHT) or c == d for c, d in zip(columns, columns[1:])):
        problems.append("columns")
        print("the one-pixel columns of the content are blurred")
    if frame[2] - frame[0] < picture.width * 0.9:
        problems.append("maximized width")
    print("wrong: " + ", ".join(problems) if problems else f"window {frame[2] - frame[0]}x{frame[3] - frame[1]} at {percent} %")
    return 1 if problems else 0


sys.exit(main())
