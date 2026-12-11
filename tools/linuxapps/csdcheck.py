#!/usr/bin/env python3
"""Verdict for csdbar.sh: one bar, drag, edge resize, maximize and minimize of the client-side-decorated Firefox."""
import sys
from PIL import Image

TOLERANCE = 12
MIN_DRAG = 20
MIN_RESIZE = 40


def load(out, name):
    try:
        return Image.open(f"{out}/{name}.ppm").convert("RGB")
    except OSError:
        return None


def bbox(img):
    """Bounding box of everything that is not the desktop background (taken from the corner pixel)."""
    bg = img.getpixel((2, img.size[1] - 2))
    px = img.load()
    xs, ys = [], []
    for y in range(0, img.size[1], 2):
        for x in range(0, img.size[0], 2):
            p = px[x, y]
            if max(abs(p[i] - bg[i]) for i in range(3)) > TOLERANCE:
                xs.append(x)
                ys.append(y)
    return (min(xs), min(ys), max(xs), max(ys)) if xs else None


def main():
    if sys.argv[1] == "--bbox":
        box = bbox(Image.open(sys.argv[2]).convert("RGB"))
        print(*box if box else (0, 0, 0, 0))
        return
    out = sys.argv[1]
    res = []
    imgs = {n: load(out, n) for n in ("idle", "moved", "resized", "maximized", "minimized")}
    boxes = {n: bbox(i) if i else None for n, i in imgs.items()}
    idle, moved, resized, maxed, mini = (boxes[n] for n in ("idle", "moved", "resized", "maximized", "minimized"))
    res.append(("window shown", idle is not None))
    # One bar: the strip row right under the window top is the Firefox tab strip, not a server title bar.
    # The server bar would add ~24-30 px of a different colour above it.
    if idle:
        top = imgs["idle"].getpixel((idle[0] + 700, idle[1] + 4))
        below = imgs["idle"].getpixel((idle[0] + 700, idle[1] + 60))
        res.append(("one bar: strip colour at top", top != below and top[0] > 200))
    if idle and moved:
        res.append(("drag moves window", abs(moved[0] - idle[0]) >= MIN_DRAG or abs(moved[1] - idle[1]) >= MIN_DRAG))
    if moved and resized:
        res.append(("edge resize shrinks window", moved[2] - resized[2] >= MIN_RESIZE))
    if resized and maxed:
        res.append(("maximize fills screen", maxed[0] <= 4 and maxed[2] - maxed[0] > resized[2] - resized[0] + MIN_RESIZE))
    if maxed:
        res.append(("minimize hides window", mini is None or (mini[2] - mini[0]) < (maxed[2] - maxed[0]) // 2))
    bad = [n for n, ok in res if not ok]
    for n, ok in res:
        print(("ok   " if ok else "FAIL ") + n)
    print(("red " + ", ".join(bad)) if bad else "green")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
