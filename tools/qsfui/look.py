#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Pixel checks of the quick settings look (Windows 11 style): usage look.py <serial> <open.ppm> <on.ppm> <scale> [<power.ppm>]
# open.ppm: panel at rest; on.ppm: the same after a tile was switched on; power.ppm: the power page
# Every check prints OK/FAIL; exit status 1 when any FAIL.
import re
import sys

MIN_TEXT_CONTRAST = 4.5
COLOUR_TOL = 8
INK_DIST = 90
ICON_INK_PER_SC2 = 40
BRIGHT_MIN_K, BRIGHT_MAX_K = 20, 200


def read_ppm(path):
    d = open(path, "rb").read()
    f, at = [], 2
    while len(f) < 3:
        while d[at:at + 1].isspace():
            at += 1
        s = at
        while not d[at:at + 1].isspace():
            at += 1
        f.append(int(d[s:at]))
    return f[0], f[1], d[at + 1:]


def lum(c):
    def lin(v):
        v /= 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2])


def contrast(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def dist(a, b):
    return abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])


def kv(line):
    return {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", line)}


class Shot:
    def __init__(self, path):
        self.w, self.h, self.pix = read_ppm(path)

    def px(self, x, y):
        o = (y * self.w + x) * 3
        return self.pix[o], self.pix[o + 1], self.pix[o + 2]

    def box(self, x, y, w, h):
        return [self.px(xx, yy) for yy in range(y, y + h) for xx in range(x, x + w)
                if 0 <= xx < self.w and 0 <= yy < self.h]

    def farthest(self, x, y, w, h, ref):
        return max(self.box(x, y, w, h), key=lambda c: dist(c, ref), default=ref)


def main():
    serial = open(sys.argv[1], "rb").read().decode("latin1").splitlines()
    shot = Shot(sys.argv[2])
    shot_on = Shot(sys.argv[3])
    sc = int(sys.argv[4])
    power = Shot(sys.argv[5]) if len(sys.argv) > 5 else None
    out = []

    def ok(c, msg):
        out.append(("OK    " if c else "FAIL  ") + msg)

    def rects(prefix):
        got = {}
        for l in serial:
            if l.startswith(prefix):
                d = kv(l)
                if "n" in d and "x" in d:
                    got[d["n"]] = d
        return got

    opens = [kv(l) for l in serial if l.startswith("qs: open ")]
    if not opens:
        print("FAIL  no 'qs: open'")
        return 1
    qx, qy, qw, qh = (opens[-1][k] for k in ("x", "y", "w", "h"))
    bg = shot.px(qx + 3 * sc, qy + qh // 2)
    cells, plates = rects("qs: kachel n="), rects("qs: plate n=")
    syms = rects("qs: sym n=")
    ok(len(cells) >= 3, "%d tiles reported" % len(cells))

    # tile surface: one uniform colour on the plate, nothing tinted behind the label
    plate_col = {}
    for n, c in sorted(cells.items()):
        x, y = qx + c["x"], qy + c["y"]
        plate_h = plates[n]["h"] if n in plates else 48 * sc
        top = [shot.px(x + c["w"] * k // 4, y + 3 * sc) for k in (1, 2, 3)]
        bot = [shot.px(x + c["w"] * k // 4, y + plate_h - 3 * sc) for k in (1, 2, 3)]
        ref = top[0]
        plate_col[n] = ref
        ok(all(dist(p, ref) <= COLOUR_TOL for p in top + bot),
           "tile %d: the plate surface is one colour (%s)" % (n, ref))
        lab_y = y + plate_h + 3 * sc
        edge = [shot.px(x + sc, lab_y + k * 4 * sc) for k in range(4)] + \
               [shot.px(x + c["w"] - 2 * sc, lab_y + k * 4 * sc) for k in range(4)]
        ok(all(dist(p, bg) <= COLOUR_TOL for p in edge),
           "tile %d: no plate or tint behind the label (edges equal the panel %s)" % (n, bg))
        text = shot.farthest(x + 4 * sc, lab_y, c["w"] - 8 * sc, 14 * sc, bg)
        ok(contrast(text, bg) >= MIN_TEXT_CONTRAST,
           "tile %d: label text contrast %.1f >= %.1f" % (n, contrast(text, bg), MIN_TEXT_CONTRAST))

    # icons on the active tiles: present, not a dot, readable on the accent
    active = [n for n in cells if syms.get(n, {}).get("to") == 1]
    ok(len(active) >= 1, "%d active tiles to look at" % len(active))
    for n in active:
        ix, iy, size = syms[n]["x"], syms[n]["y"], 20 * sc
        plate = shot_on.px(ix + size // 2, iy - 3 * sc)
        ink_px = [c for c in shot_on.box(ix, iy, size, size) if dist(c, plate) > INK_DIST]
        ok(len(ink_px) >= ICON_INK_PER_SC2 * sc * sc,
           "tile %d: the icon has %d ink pixels (a lone dot is about 12, need %d)" % (n, len(ink_px), ICON_INK_PER_SC2 * sc * sc))
        best = shot_on.farthest(ix, iy, size, size, plate)
        ok(contrast(best, plate) >= MIN_TEXT_CONTRAST,
           "tile %d: icon %s on plate %s has contrast %.1f >= %.1f" % (n, best, plate, contrast(best, plate), MIN_TEXT_CONTRAST))

    # icon buttons: nothing but the panel at rest (no box, no border)
    flat = []
    for l in serial:
        if l.startswith("qs: mutebtn"):
            d = kv(l)
            flat.append(("speaker", qx + d["x"], qy + d["y"], d["w"], d["h"]))
        if l.startswith("qs: fussb"):
            d = kv(l)
            flat.append(("footer %d" % d["n"], d["x"], d["y"], d["w"], d["h"]))
    ok(len(flat) >= 2, "%d icon buttons to look at" % len(flat))
    for name, x, y, w, h in flat:
        ring = [shot.px(x + 1, y + h // 2), shot.px(x + w - 2, y + h // 2), shot.px(x + w // 2, y + 1),
                shot.px(x + w // 2, y + h - 2), shot.px(x + 2, y + 2), shot.px(x + w - 3, y + h - 3)]
        near = shot.px(max(x - 3 * sc, 0), y + h // 2)
        ok(all(dist(p, near) <= COLOUR_TOL for p in ring),
           "%s button: no box or border at rest (edge pixels equal the panel %s)" % (name, near))

    # slider value == what the system reports
    sysv = next((kv(l) for l in serial if l.startswith("qs: sys ")), None)
    bright = next((kv(l) for l in serial if l.startswith("qs: bright is=")), None)
    vol = next((kv(l) for l in serial if l.startswith("qs: vol is=")), None)
    if sysv and bright:
        want = min(max(sysv["bright"], BRIGHT_MIN_K), BRIGHT_MAX_K)
        ok(abs(bright["is"] - want) <= 1, "brightness slider %d == system %d (range %d..%d)" % (bright["is"], want, BRIGHT_MIN_K, BRIGHT_MAX_K))
    else:
        ok(False, "no 'qs: sys' / 'qs: bright is' line to compare")
    if sysv and vol:
        want = min(sysv["vol"], 100) if sysv["ready"] == 1 else 0
        ok(vol["is"] == want, "volume slider %d == system %d (audio ready=%d)" % (vol["is"], want, sysv["ready"]))
    else:
        ok(False, "no 'qs: sys' / 'qs: vol is' line to compare")

    if power:
        rows = rects("qs: pwrow n=")
        ok(len(rows) == 4 and any(l.startswith("qs: power page") for l in serial),
           "the battery button opened the power page with %d rows (3 profiles + saver)" % len(rows))
        gx, gy = [kv(l) for l in serial if l.startswith("qs: geo ")][-1]["x"], [kv(l) for l in serial if l.startswith("qs: geo ")][-1]["y"]
        on_marks = 0
        for n, r in sorted(rows.items()):
            if n > 2:
                continue
            mx = gx + r["x"] + (12 + 9) * sc
            my = gy + r["y"] + r["h"] // 2
            if dist(power.px(mx, my), bg) > INK_DIST:
                on_marks += 1
        ok(on_marks == 1, "exactly one profile row is marked as selected (%d)" % on_marks)
        ok(any(l.startswith("qs: power prof") for l in serial), "a click on a profile row reached the power service")
    print("\n".join(out))
    return 0 if all(o.startswith("OK") for o in out) else 1


sys.exit(main())
