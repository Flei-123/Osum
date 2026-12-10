#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Quick-settings Wi-Fi list: geometry from the serial trace plus a duplicate-name check on the screenshot text.
#   rowcheck.py <serial.txt> <words.txt>   words.txt = one OCR word per line (see list.sh)
#   rowcheck.py --selftest                         the checks must reject deliberately broken inputs
import re
import sys

OFFSCREEN = 1 << 39  # the trace prints clipped nodes with y near 2^40
KEY_BACK, KEY_REFRESH, KEY_ETH, KEY_ROW0, KEY_PHEAD = 40, 49, 46, 60, 69
# OCR sometimes glues one stray character to a word
NAME_RE = re.compile(r"^(Fake-\d\d|OrientFake)\w?$")


def snapshots(lines):
    snaps = []
    for l in lines:
        if l.startswith("qsnet: page h="):
            snaps.append({"box": {}})
            continue
        m = re.match(r"qsnet: box k=(\d+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)", l)
        if m and snaps:
            k, x, y, w, h = (int(v) for v in m.groups())
            snaps[-1]["box"][k] = (x, y, w, h)
    return snaps


def list_snapshots(snaps):
    # The first picture with rows after the page opened is the unscrolled list (no inline panel open yet).
    for s in snaps:
        b = s["box"]
        if KEY_PHEAD not in b and KEY_ROW0 in b and KEY_BACK in b and KEY_REFRESH in b:
            return [s]
    return []


def check_geometry(snaps, ok):
    tops = list_snapshots(snaps)
    ok(bool(tops), "%d top-of-list snapshots with rows" % len(tops))
    for s in tops[:1]:
        b = s["box"]
        rows = sorted(k for k in b if k == KEY_ETH or KEY_ROW0 <= k < KEY_ROW0 + 8)
        first = b[rows[0]]
        ok(first[1] < OFFSCREEN, "the first row is on the page, not scrolled out (y=%d)" % first[1])
        vis = [k for k in rows if b[k][1] < OFFSCREEN]
        ok(len({b[k][0] for k in vis}) == 1, "all visible rows share one x (%s)" % sorted({b[k][0] for k in vis}))
        ok(len({b[k][2] for k in vis}) == 1, "all visible rows share one width (%s)" % sorted({b[k][2] for k in vis}))
        back = b[KEY_BACK]
        ok(all(b[k][1] >= back[1] + back[3] for k in vis), "no row starts above the bottom of the header (%d)" % (back[1] + back[3]))
        foot = b[KEY_REFRESH]
        shown = [k for k in vis if b[k][1] < foot[1]]
        ok(all(b[k][1] + b[k][3] <= foot[1] for k in shown), "no row reaches into the footer (top %d)" % foot[1])


def check_names_once(words, ok):
    names = [NAME_RE.match(w).group(1) for w in words if NAME_RE.match(w)]
    ok(bool(names), "%d network names read from the picture" % len(names))
    dup = sorted({n for n in names if names.count(n) > 1})
    ok(not dup, "every network name is drawn exactly once (twice: %s)" % ", ".join(dup))


def run(serial_text, words):
    out = []

    def ok(c, msg):
        out.append(("OK    " if c else "FAIL  ") + msg)

    check_geometry(snapshots(serial_text.splitlines()), ok)
    check_names_once(words, ok)
    return out


def trace(rows_y):
    # Synthetic trace for the selftest: header 32..96, three rows of 96 px, footer at 788.
    lines = ["qsnet: page h=884"]
    lines.append("qsnet: box k=49 x=640 y=788 w=64 h=64")
    lines.append("qsnet: box k=40 x=32 y=32 w=64 h=64")
    for i, y in enumerate(rows_y):
        lines.append("qsnet: box k=%d x=32 y=%d w=652 h=96" % (60 + i, y))
    return "\n".join(lines)


def selftest():
    good = run(trace([130, 234, 338]), ["Fake-00", "Fake-01"])
    cases = [
        ("shifted rows", run(trace([1099511627776, 1099511627776, 26]), ["Fake-00"])),
        ("list slid under the header", run(trace([40, 144, 248]), ["Fake-00"])),
        ("name twice", run(trace([130, 234, 338]), ["Fake-00", "Fake-00"])),
    ]
    bad_good = [l for l in good if l.startswith("FAIL")]
    if bad_good:
        print("\n".join(good))
        return 1
    status = 0
    for name, res in cases:
        if not any(l.startswith("FAIL") for l in res):
            print("FAIL  selftest: broken input '%s' was accepted" % name)
            status = 1
        else:
            print("OK    selftest: broken input '%s' is rejected" % name)
    return status


def main():
    if sys.argv[1:] == ["--selftest"]:
        return selftest()
    serial = open(sys.argv[1], "rb").read().decode("latin1")
    words = [w.strip() for w in open(sys.argv[2], errors="replace")]
    res = run(serial, words)
    print("\n".join(res))
    return 1 if any(l.startswith("FAIL") for l in res) else 0


if __name__ == "__main__":
    sys.exit(main())
