# SPDX-License-Identifier: GPL-2.0-only
"""Element names of drive.py for popup gates.

    app.<prog>.<key>   control with that fUi key (`<prog>: rect ... key=`), placed by the client origin the
                       program reported first (`wlib: texts ax= ay=`, fuiscene.say_texts)
    poprow<n>          n-th shown row (0-based) of the open popup window (`popup: geom` + `menu: rows`)
    tip                the tooltip window (`tip: geom`)
"""
import re


def _last(pattern, text):
    found = None
    for found in re.finditer(pattern, text):
        pass
    return found


def _app(name, text):
    _, prog, key = name.split(".")
    m = _last(r"%s: rect id=\d+ kind=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+) key=%d\b" % (re.escape(prog), int(key)), text)
    # the program reports its origin right after its first rectangles; other programs report theirs at other times
    start = text.find("%s: rect " % prog)
    at = re.search(r"wlib: texts ax=(\d+) ay=(\d+)", text[start:]) if start >= 0 else None
    if m is None or at is None:
        return None
    x, y, w, h = (int(v) for v in m.groups())
    return (int(at.group(1)) + x, int(at.group(2)) + y, w, h)


def _row(index, text):
    pop = _last(r"popup: geom x=(\d+) y=(\d+) w=(\d+) h=(\d+)", text)
    rows = _last(r"menu: rows zh=(\d+) ys=([\d,]+)", text)
    if pop is None or rows is None:
        return None
    tops = [int(v) for v in rows.group(2).split(",")]
    if index >= len(tops):
        return None
    return (int(pop.group(1)), int(pop.group(2)) + tops[index], int(pop.group(3)), int(rows.group(1)))


def rect(name, text):
    """(x, y, w, h) on screen, or None."""
    if name.startswith("app."):
        return _app(name, text)
    if name.startswith("poprow"):
        return _row(int(name[6:]), text)
    if name == "tip":
        m = _last(r"tip: geom x=(\d+) y=(\d+) w=(\d+) h=(\d+)", text)
        return None if m is None else tuple(int(v) for v in m.groups())
    return None
