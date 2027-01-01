#!/usr/bin/env python3
"""Verdict for csdbar.sh: one bar, drag, edge resize, maximize and minimize of the client-side-decorated Firefox."""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "gtktheme"))
import nativetokens  # noqa: E402
from PIL import Image  # noqa: E402

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")

TOLERANCE = 12
# Caption button centres left of the window's right edge (close, maximize, minimize) and the glyph box around them;
# geometry = native frame tokens (tools/gtktheme/nativetokens.py), screen px at scale `scale_pct`.
GLYPH_RADIUS = 7
MIN_GLYPH_PIXELS = 8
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


def glyph_pixels(img, cx, cy):
    """Pixels in the glyph box that differ from the box corner (the button background)."""
    px = img.load()
    bg = px[cx - GLYPH_RADIUS, cy - GLYPH_RADIUS]
    count = 0
    for y in range(cy - GLYPH_RADIUS, cy + GLYPH_RADIUS + 1):
        for x in range(cx - GLYPH_RADIUS, cx + GLYPH_RADIUS + 1):
            p = px[x, y]
            if max(abs(p[i] - bg[i]) for i in range(3)) > TOLERANCE:
                count += 1
    return count


def buttons_drawn(img, box, scale_pct=100):
    """True when all three caption buttons show a glyph; the tab-list arrow alone must not pass."""
    geo = nativetokens.shell_vars(scale_pct)
    centres = (geo["CLOSE_BTN_FROM_RIGHT"], geo["MAX_BTN_FROM_RIGHT"], geo["MIN_BTN_FROM_RIGHT"])
    return all(glyph_pixels(img, box[2] - dx, box[1] + geo["CAPTION_MID_Y"]) >= MIN_GLYPH_PIXELS for dx in centres)


def launcher_is_csd():
    """The shipped launcher must not force a system title bar: that is what hid the caption buttons on the device."""
    launcher = "".join(open(os.path.join(REPO, "kernel/user", n)).read() for n in ("xfxrun.fi", "fxenv.fi", "fxprofile.fi"))
    prefs = open(os.path.join(REPO, "assets/xfx/user.js")).read()
    return "GTK_CSD" not in launcher and "MOZ_GTK_TITLEBAR_DECORATION" not in launcher and 'browser.tabs.inTitlebar", 1' in prefs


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
    res.append(("launcher and user.js ask for client-side decoration", launcher_is_csd()))
    res.append(("window shown", idle is not None))
    # One bar: the strip row right under the window top is the Firefox tab strip, not a server title bar.
    # The server bar would add ~24-30 px of a different colour above it.
    if idle:
        top = imgs["idle"].getpixel((idle[0] + 700, idle[1] + 4))
        below = imgs["idle"].getpixel((idle[0] + 700, idle[1] + 60))
        res.append(("one bar: strip colour at top", top != below and top[0] > 200))
    if idle:
        res.append(("close, maximize and minimize buttons drawn", buttons_drawn(imgs["idle"], idle, int(os.environ.get("CSD_SCALE_PCT", "100")))))
    if idle and moved:
        res.append(("drag moves window", abs(moved[0] - idle[0]) >= MIN_DRAG or abs(moved[1] - idle[1]) >= MIN_DRAG))
    if moved and resized:
        res.append(("edge resize shrinks window", moved[2] - resized[2] >= MIN_RESIZE))
    if resized and maxed:
        res.append(("maximize fills screen", maxed[0] <= 4 and maxed[2] - maxed[0] > resized[2] - resized[0] + MIN_RESIZE))
    if maxed:
        res.append(("minimize hides window", mini is None or (mini[2] - mini[0]) < (maxed[2] - maxed[0]) // 2))
    dbl_max, dbl_restore, closed = (load(out, n) for n in ("dbl_max", "dbl_restore", "closed"))
    if dbl_max and idle:
        b = bbox(dbl_max)
        res.append(("double click on the strip maximizes", b is not None and b[2] - b[0] > idle[2] - idle[0] + MIN_RESIZE))
    if dbl_restore and dbl_max:
        b, m = bbox(dbl_restore), bbox(dbl_max)
        res.append(("second double click restores", b is not None and m is not None and m[2] - m[0] - (b[2] - b[0]) >= MIN_RESIZE))
    if closed:
        b = bbox(closed)
        res.append(("close button ends the window", b is None or b[2] - b[0] < (idle[2] - idle[0]) // 2))
    bad = [n for n, ok in res if not ok]
    for n, ok in res:
        print(("ok   " if ok else "FAIL ") + n)
    print(("red " + ", ".join(bad)) if bad else "green")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
