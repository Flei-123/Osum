#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import measure as M  # noqa: E402

PASS = FAIL = 0


def ok(msg):
    global PASS
    PASS += 1
    print("  OK    " + msg)


def bad(msg):
    global FAIL
    FAIL += 1
    print("  FAIL  " + msg)


def check(cond, msg):
    (ok if cond else bad)(msg)


def px(im, x, y):
    return im.getpixel((x, y))[:3]


def ink_box(im, box, bg, thr=60):
    x0, y0, x1, y1 = box
    xs, ys = [], []
    for y in range(y0, y1):
        for x in range(x0, x1):
            p = px(im, x, y)
            if sum(abs(a - b) for a, b in zip(p, bg)) > thr:
                xs.append(x)
                ys.append(y)
    if not xs:
        return None
    return min(xs), min(ys), max(xs), max(ys)


def main(argv):
    d = argv[0]

    def png(n):
        return Image.open(os.path.join(d, n + ".png")).convert("RGB")

    print("== A. the interface face")
    try:
        from fontTools.ttLib import TTFont
        t = TTFont(os.path.join(ROOT, "assets", "osum-sans.ttf"))
        cm = t.getBestCmap()
        need = [ord(c) for c in "ÄÖÜäöüß€–…“”"]
        check(all(c in cm for c in need), "the face has the German letters, the euro sign, dashes and quotes")
        kp = len(t["kern"].kernTables[0].kernTable)
        check(kp >= 5000, "pair kerning: %d pairs (the old face had 2447)" % kp)
        adv = sum(t["hmtx"][cm[ord(c)]][0] for c in "Search programs Einstellungen Darstellung")
        print("        advance of a sample line: %.1f px at 15 px" % (adv * 15 / t["head"].unitsPerEm))
    except ImportError:
        print("        (fontTools missing -- face not measured)")

    print("== B. the wallpaper")
    s1 = png("01-schreibtisch")
    share = M.wallpaper_blockiness(os.path.join(d, "01-schreibtisch.png"))
    check(share <= 0.60, "equal-neighbour share in the tree line: %.3f (nearest-neighbour stretch: 0.721)" % share)

    print("== C. frosted surfaces follow the rounded shape")
    ser = open(os.path.join(d, "serial.txt"), "rb").read().decode("latin-1") if os.path.exists(os.path.join(d, "serial.txt")) else ""
    gm = re.findall(r"launcher: geom x=(\d+) y=(\d+) w=(\d+) h=(\d+)", ser)
    gx, gy = (int(gm[-1][0]), int(gm[-1][1])) if gm else (8, 300)
    lm = re.findall(r"launcher: rect id=2 kind=5 x=(\d+) y=(\d+) w=(\d+) h=(\d+)", ser)
    lx, ly, lw, lh = (int(v) for v in lm[-1]) if lm else (20, 100, 600, 300)
    n, tot = M.corner_halo(os.path.join(d, "02-startmenue.png"), os.path.join(d, "01-schreibtisch.png"), x0=gx, y0=gy)
    check(n == 0, "pixels outside the corner arc of the start menu that differ from the picture without it: %d of %d (before: %d)" % (n, tot, tot))

    print("== D. a selection is an accent plate, a focused field has an indicator bar")
    s2 = png("02-startmenue")
    s2b = png("02b-suche")

    def is_accent(p):
        return p[2] > 180 and p[0] < 120

    def longest_run(im, y, x0, x1):
        best = cur = 0
        for x in range(x0, x1):
            cur = cur + 1 if is_accent(px(im, x, y)) else 0
            best = max(best, cur)
        return best

    bar_rows = [y for y in range(gy, gy + 200) if longest_run(s2b, y, gx, gx + 640) >= 300]
    check(1 <= len(bar_rows) <= 4, "the focused search field has an accent indicator bar: %d rows of 300+ accent pixels" % len(bar_rows))
    chip = [(x, y) for y in range(gy + 80, gy + 200) for x in range(gx, gx + 200) if is_accent(px(s2b, x, y))]
    check(len(chip) >= 2000, "the selected filter chip is an accent plate: %d accent pixels" % len(chip))
    if chip:
        cx0, cy0 = min(c[0] for c in chip), min(c[1] for c in chip)
        cx1, cy1 = max(c[0] for c in chip), max(c[1] for c in chip)
        txt = max((px(s2b, x, y) for x in range(cx0, cx1) for y in range(cy0, cy1)), key=lambda p: sum(p))
        check(M.contrast(txt, px(s2b, cx0 + 3, cy0 + 3)) >= 4.5, "the chip text keeps contrast %.1f:1 (>= 4.5)" % M.contrast(txt, px(s2b, cx0 + 3, cy0 + 3)))
    else:
        bad("no selected chip found")

    print("== E. program icons are vector art at the size of the surface")
    bar_bg = px(s2, 600, 780)
    sizes = []
    for cx in range(48, 208, 40):
        b = ink_box(s2, (cx, 764, cx + 40, 797), bar_bg)
        if b:
            sizes.append(max(b[2] - b[0], b[3] - b[1]) + 1)
    if len(sizes) >= 3:
        check(max(sizes) >= 22 and min(sizes) >= 16, "pinned taskbar icons are %s px at their longest side (Windows 11: 24 px glyph, none below 16)" % sizes)
    else:
        bad("no taskbar icons found")
    avatar = ink_box(s2b, (gx + 20, gy + 340, gx + 80, gy + 400), px(s2b, gx + 100, gy + 360), thr=120)
    if avatar:
        h = avatar[3] - avatar[1] + 1
        check(h >= 28, "start menu user icon is %d px high (>= 28)" % h)
    else:
        bad("no start menu user icon found")

    print("== F. cost")
    sp = os.path.join(d, "serial.txt")
    full = None
    if os.path.exists(sp):
        for ln in open(sp, "rb"):
            m = re.search(rb"wmbench2: compose full=(\d+) us", ln)
            if m:
                full = int(m.group(1))
    if full is None:
        bad("no wmbench2 line in the serial log")
    else:
        check(full <= 16000, "a full-screen composition costs %d us (budget 16000 us for 60 Hz)" % full)

    print("DESIGN: %d passed, %d failed" % (PASS, FAIL))
    return 0 if FAIL == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
