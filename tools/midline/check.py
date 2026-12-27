#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import measure as M  # noqa: E402
from PIL import Image  # noqa: E402

# where things are in a row, from the left edge of its list
LIST_ICON = (26, 52)
NAV_BARE = 180
NAV_ICON = (10, 32)
NAV_NAME = 38
NAME_W = 54
PLACE_H = 38
MENU_BARE = 6
MENU_NAME = 42
MENU_TEXT_OFF = 1.5   # capitals stand on the middle line, the measured small letters are 3 px lower than those
CORNER = 12   # the round corner of the window is no part of a caption glyph

PASS = FAIL = 0


def check(c, m):
    global PASS, FAIL
    if c:
        PASS += 1
    else:
        FAIL += 1
    print(("  OK    " if c else "  FAIL  ") + m)


def main(out):
    t = open(os.path.join(out, "serial.txt"), "rb").read().decode("latin-1")
    g = re.findall(r"explorer: geom x=(\d+) y=(\d+) w=(\d+) h=(\d+)", t)
    check(bool(g), "the file manager reports its window")
    if not g:
        return
    gx, gy = int(g[-1][0]), int(g[-1][1])
    c = re.findall(r"wm: fen i=\d+ id=\d+ x=%d y=%d [^\n]*? bar=(\d+) capw=\d+ fr=(\d+)" % (gx, gy), t)
    bar, fr = (int(c[-1][0]), int(c[-1][1])) if c else (32, 1)
    ox, oy = gx + fr, gy + fr + bar + 1
    if re.search(r"explorer: strip h=\d+", t):
        oy = gy + fr
    rects = {}
    for m in re.finditer(r"explorer: rect id=(\d+) kind=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)", t):
        rects[int(m.group(1))] = tuple(int(v) for v in m.groups()[1:])
    kinds = re.findall(r"explorer: navrows ([hpus]+)", t)
    kinds = kinds[-1] if kinds else ""
    im = Image.open(os.path.join(out, "01-explorer.ppm")).convert("RGB")
    check(26 in rects, "the detail list reports its rectangle (`explorer: rect id=26`; a torn serial line loses it)")
    if 26 not in rects:
        return
    lx, ly, lw, lh = rects[26]
    X = ox + lx
    # the window says where its first row and the names in it are: the style sheet decides both
    said = re.findall(r"explorer: rows x=(\d+) base=\d+ zh=(\d+) top=(\d+)", t)
    check(bool(said), "the detail list reports its rows")
    if not said:
        return
    name_x, zh, first = (int(v) for v in said[-1])
    top, name_x = oy + first, ox + name_x
    # the first row is the marked one: its fill is no ink, so the measuring starts below it
    bg = im.getpixel((X + lw - 40, top + zh + zh // 2))[:3]
    res = M.rows(im, top + zh, zh, 6, X + LIST_ICON[0], X + LIST_ICON[1], name_x, name_x + NAME_W, bg)
    nrow = 0
    for i, r in enumerate(res):
        if r is None:
            continue
        nrow += 1
        ic, tc, rc = r[0], r[1], r[2]
        check(abs(ic - rc) <= 1.0 and abs(tc - rc) <= 1.0,
              "detail list row %d: icon %+.1f, text %+.1f from the row centre" % (i, ic - rc, tc - rc))
    check(nrow >= 4, "%d detail rows measured" % nrow)
    tops = re.findall(r"explorer: navy((?: \d+)+)", t)
    if 24 in rects and kinds and tops:
        X = ox + rects[24][0]
        measured = 0
        for i, (k, y0) in enumerate(zip(kinds, (oy + int(v) for v in tops[-1].split()))):
            if k == "h":
                continue
            bg = im.getpixel((X + NAV_BARE, y0 + PLACE_H // 2))[:3]
            r = M.rows(im, y0, PLACE_H, 1, X + NAV_ICON[0], X + NAV_ICON[1], X + NAV_NAME, X + NAV_NAME + NAME_W, bg)[0]
            if r is None:
                continue
            ic, tc, rc = r[0], r[1], r[2]
            measured += 1
            check(abs(ic - rc) <= 1.0 and abs(tc - rc) <= 1.0,
                  "navigation row %d (%s): icon %+.1f, text %+.1f" % (i, k, ic - rc, tc - rc))
        check(measured >= 5, "%d navigation rows measured" % measured)
    for rid in (4, 5, 6, 7, 30, 31, 32, 33, 34, 35, 36, 37):
        if rid not in rects:
            continue
        bx, by, bw, bh = rects[rid]
        X, Y = ox + bx, oy + by
        bgp = im.getpixel((X + 1, Y + 1))[:3]
        ys = [yy for yy in range(Y, Y + bh)
              if any(sum(abs(a - b) for a, b in zip(im.getpixel((xx, yy))[:3], bgp)) > 150
                     for xx in range(X + 6, X + bw - 6))]
        if ys:
            off = (min(ys) + max(ys)) / 2.0 - (Y + (bh - 1) / 2.0)
            check(abs(off) <= 1.0, "icon button %d: icon %+.1f from the middle" % (rid, off))
    wm = re.findall(r"wm: fen i=\d+ id=\d+ x=%d y=%d w=(\d+) h=\d+ [^\n]*? bar=(\d+) capw=\d+ fr=(\d+)" % (gx, gy), t)
    if wm:
        ww, tbar, tfr = (int(v) for v in wm[-1])
        cy_bar = gy + tfr + (tbar - 1) / 2.0
        tbg = im.getpixel((gx + tfr + 3, int(cy_bar)))[:3]
        rows = []
        for yy in range(gy + tfr, gy + tfr + tbar):
            n = 0
            for xx in range(gx + tfr + 8, gx + tfr + 140):
                px = im.getpixel((xx, yy))[:3]
                if sum(abs(a - b) for a, b in zip(px, tbg)) > 150:
                    n += 1
            rows.append(n)
        if rows and max(rows) > 0 and oy == gy + fr + bar + 1:
            inked = [i for i, n in enumerate(rows) if n > 0]
            solid = [i for i, n in enumerate(rows) if n * 100 >= max(rows) * 35]
            top = inked[0]
            bot = tbar - 1 - solid[-1]
            check(abs(top - bot) <= 1, "title bar: the gap above the title is %d px, below its baseline %d px" % (top, bot))
        for nm, k in (("minimise", 3), ("maximise", 2), ("close", 1)):
            x1 = gx + ww - tfr - 46 * (k - 1)
            box = M.ink_box(im, x1 - 46 + CORNER, gy + tfr + CORNER, x1 - CORNER, gy + tfr + tbar - CORNER, tbg, 150)
            if box:
                off = (box[2] + box[3]) / 2.0 - cy_bar
                check(abs(off) <= 1.0, "title bar: the %s glyph is %+.1f from the middle of the bar" % (nm, off))
    p2 = os.path.join(out, "02-tabs.ppm")
    if os.path.exists(p2):
        t2 = Image.open(p2).convert("RGB")
        for rid in (50, 51):
            if rid in rects:
                bx, by, bw, bh = rects[rid]
                X, Y = ox + bx, oy + by
                tb = t2.getpixel((X + 3, Y + bh // 2))[:3]
                r = M.ink_box(t2, X + 12, Y + 3, X + min(bw - 30, 80), Y + bh - 3, tb, 150)
                if r:
                    off = (r[2] + r[3]) / 2.0 - (Y + (bh - 1) / 2.0)
                    check(abs(off) <= 1.0, "tab %d: the label is %+.1f from the middle of the tab" % (rid - 49, off))
    p3 = os.path.join(out, "03-menu.ppm")
    mr = re.findall(r"explorer: menurect wx=(\d+) wy=(\d+)", t)
    rows_said = re.findall(r"menu: rows zh=(\d+) ys=([0-9,]+)", t)
    if os.path.exists(p3) and mr and rows_said:
        t3 = Image.open(p3).convert("RGB")
        mx, my = (int(v) for v in mr[-1])
        mzh = int(rows_said[-1][0])
        mbg = t3.getpixel((mx + MENU_BARE, my + mzh))[:3]
        done = 0
        for rI, up in enumerate(int(v) for v in rows_said[-1][1].split(",")[:8]):
            y0 = my + up
            r = M.band_center(t3, mx + MENU_NAME, mx + MENU_NAME + NAME_W, y0 + 2, y0 + mzh - 2, mbg)
            if r:
                done += 1
                check(abs(r[0] - (y0 + (mzh - 1) / 2.0)) <= MENU_TEXT_OFF, "menu row %d: the text is %+.1f from the middle of the row" % (rI, r[0] - (y0 + (mzh - 1) / 2.0)))
        check(done >= 4, "%d menu rows measured" % done)
    gm = re.findall(r"taskbar: geom edge=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)", t)
    if gm:
        bx0, by0, bw0, bh0 = (int(v) for v in gm[-1])
        # the bar window is higher than the glass it shows: the middle is that of the app island
        island = re.findall(r"taskbar: island 0 x=(\d+) y=(\d+) w=(\d+) h=(\d+)", t)[-1]
        ix0, iy0, iw0, ih0 = (int(v) for v in island)
        cy_t = iy0 + (ih0 - 1) / 2.0
        bgt = im.getpixel((ix0 + iw0 // 2, iy0 + 4))[:3]
        pins = re.findall(r"taskbar: pin (\w+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)", t)
        seen = set()
        for nm, px_, py_, pw_, ph_ in pins:
            if nm in seen:
                continue
            seen.add(nm)
            px_, py_, pw_, ph_ = int(px_), int(py_), int(pw_), int(ph_)
            box = M.ink_box(im, bx0 + px_ + 4, by0 + py_ + 2, bx0 + px_ + pw_ - 4, by0 + py_ + ph_ - 6, bgt, 120)
            if box:
                off = (box[2] + box[3]) / 2.0 - (by0 + py_ + (ph_ - 7) / 2.0 - 0.5)
                check(abs((box[2] + box[3]) / 2.0 - cy_t) <= 2.0, "task bar: the icon of %s is %+.1f from the middle of the bar" % (nm, (box[2] + box[3]) / 2.0 - cy_t))
        ts = re.findall(r"taskbar: start x=(\d+) y=(\d+) w=(\d+) h=(\d+)", t)
        if ts:
            sx_, sy_, sw_, sh_ = (int(v) for v in ts[-1])
            box = M.ink_box(im, bx0 + sx_ + 4, by0 + sy_ + 2, bx0 + sx_ + sw_ - 4, by0 + sy_ + sh_ - 2, bgt, 120)
            if box:
                off = (box[2] + box[3]) / 2.0 - cy_t
                check(abs(off) <= 1.5, "task bar: the start icon is %+.1f from the middle of the bar" % off)


if __name__ == "__main__":
    main(sys.argv[1])
    print("MIDLINE: %d passed, %d failed" % (PASS, FAIL))
    sys.exit(1 if FAIL else 0)
