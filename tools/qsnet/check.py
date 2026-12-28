#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Wi-Fi page of the quick settings: the boxes of the trace (`qsnet: page h=`, `qsnet: box k=`) and the names in a picture.

usage: check.py page  <serial.txt> <scale>       header, rows and foot of the first list
       check.py list  <serial.txt> <scale>       a list longer than the page: scrolling, password form, saved network
       check.py names <words.txt>                one OCR word per line: every network name is drawn once
       check.py selftest                         broken input must be refused
Scale 15 = 150 percent. Prints one OK/FAIL line per point; exit status 1 on any FAIL.
"""
import re
import sys

# Points of kernel/user/qspanel/panel.fss.
PANEL_W, PAD, TOOL, ROW_H, ROW_GAP, BUTTON_H, FOOT_H, TALLEST = 448, 18, 38, 60, 4, 36, 34, 640
# Keys of kernel/user/qsnet/qsnbase.fi.
HEAD, BACK, ENTRY, CONNECT, MORE, CANCEL, SWITCH, AUTO, GO, FORGET, ROW0, MAX_ROWS = 39, 40, 41, 42, 43, 45, 55, 57, 58, 59, 60, 32
MIN_NETWORKS = 10
# OCR sometimes glues one stray character to a word.
NAME = re.compile(r"^(Fake-\d\d|OrientFake)\w?$")


class Judge:
    def __init__(self):
        self.lines = []

    def say(self, good, words):
        self.lines.append(("OK    " if good else "FAIL  ") + words)

    @property
    def failed(self):
        return any(line.startswith("FAIL") for line in self.lines)


def snapshots(lines):
    found = []
    for line in lines:
        m = re.match(r"qsnet: page h=(\d+)", line)
        if m:
            found.append({"h": int(m.group(1)), "box": {}})
            continue
        m = re.match(r"qsnet: box k=(\d+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)", line)
        if m and found:
            key, *box = (int(v) for v in m.groups())
            found[-1]["box"][key] = tuple(box)
    return found


def rows_of(snap):
    return sorted(k for k in snap["box"] if ROW0 <= k < ROW0 + MAX_ROWS)


def near(a, b, sc):
    return abs(a - b) <= 1.5 * sc


def check_foot(j, snap, sc):
    more = snap["box"].get(MORE)
    j.say(more is not None, "the way to all Wi-Fi settings is on the page")
    if more:
        j.say(near(more[1] + more[3] + PAD * sc, snap["h"], sc), "the page (%d) ends one padding below its last row (%d)" % (snap["h"], more[1] + more[3]))


def check_page(lines, sc):
    j = Judge()
    snap = next((s for s in snapshots(lines) if rows_of(s) and HEAD not in s["box"]), None)
    if snap is None:
        j.say(False, "no page with a network list in the trace")
        return j
    box = snap["box"]
    j.say(BACK in box and SWITCH in box, "the header has the way back and the Wi-Fi switch")
    if BACK in box and SWITCH in box:
        back, switch = box[BACK], box[SWITCH]
        j.say(near(back[0], PAD * sc, sc) and near(back[1], PAD * sc, sc), "the way back stands in the padding corner (%d,%d)" % back[:2])
        j.say(near(switch[0] + switch[2], (PANEL_W - PAD) * sc, 4 * sc), "the switch ends at the right padding (%d)" % (switch[0] + switch[2]))
        j.say(switch[1] < back[1] + back[3], "both stand in one row")
    rows = [box[k] for k in rows_of(snap)]
    j.say(len({(r[0], r[2]) for r in rows}) == 1, "all networks share left edge and width")
    j.say(all(near(r[3], ROW_H * sc, sc) for r in rows), "a network is %d points high" % ROW_H)
    j.say(all(near(b[1] - a[1] - a[3], ROW_GAP * sc, sc) for a, b in zip(rows, rows[1:])), "the gap between networks is %d points" % ROW_GAP)
    j.say(rows[0][1] >= (PAD + TOOL) * sc, "the first network stands below the header (%d)" % rows[0][1])
    check_foot(j, snap, sc)
    return j


def check_form(j, snaps, sc):
    form = next((s["box"] for s in snaps if ENTRY in s["box"] and HEAD in s["box"]), None)
    j.say(form is not None, "a new network opens a password form inside the list")
    if form is None:
        return
    j.say(all(k in form for k in (AUTO, CONNECT, CANCEL)), "the form holds auto-connect, Connect and Cancel")
    if CONNECT in form and CANCEL in form:
        j.say(near(form[CONNECT][3], BUTTON_H * sc, sc) and near(form[CANCEL][3], BUTTON_H * sc, sc), "its buttons are %d points high" % BUTTON_H)
        j.say(form[CANCEL][0] < form[CONNECT][0], "Connect is the last button")


def check_saved(j, snaps):
    saved = next((s["box"] for s in snaps if GO in s["box"] and FORGET in s["box"]), None)
    j.say(saved is not None and ENTRY not in saved and AUTO in saved, "a saved network opens with Connect, Forget and auto-connect, without a password field")


def check_list(lines, sc):
    j, snaps = Judge(), snapshots(lines)
    full = next((s for s in snaps if len(rows_of(s)) >= MIN_NETWORKS), None)
    j.say(full is not None, "a page with at least %d networks" % MIN_NETWORKS)
    if full:
        j.say(full["h"] <= TALLEST * sc + 1, "the page stays below %d points (%d)" % (TALLEST, full["h"]))
        last = full["box"][rows_of(full)[-1]]
        j.say(last[1] + last[3] > full["h"], "so the list has to scroll (its end %d)" % (last[1] + last[3]))
        check_foot(j, full, sc)
    opened = [HEAD in s["box"] for s in snaps]
    runs = sum(now and not before for before, now in zip([False] + opened, opened))
    j.say(runs >= 5, "networks open and fold again (%d times)" % runs)
    check_form(j, snaps, sc)
    check_saved(j, snaps)
    for pattern, what in (("qsnet: password short", "a short password is refused"),
                          ("qsnet: auto=0", "the auto-connect switch changes the profile"),
                          ("qsnet: forget", "Forget removes the profile"),
                          ("qsnet: activate rc=0", "Connect starts a saved profile")):
        j.say(any(line.startswith(pattern) for line in lines), what)
    return j


def check_names(words):
    j = Judge()
    names = [NAME.match(w).group(1) for w in words if NAME.match(w)]
    twice = sorted({n for n in names if names.count(n) > 1})
    j.say(bool(names), "%d network names read from the picture" % len(names))
    j.say(not twice, "every name is drawn once (twice: %s)" % (", ".join(twice) or "none"))
    return j


def made_up(first_y=104, gap=ROW_GAP, foot_h=FOOT_H):
    boxes = {BACK: (18, 18, 38, 38), SWITCH: (380, 20, 50, 33)}
    boxes.update({ROW0 + i: (18, first_y + i * (ROW_H + gap), 412, ROW_H) for i in range(3)})
    end = first_y + 3 * (ROW_H + gap) + 20
    boxes[MORE] = (18, end, 412, foot_h)
    return ["qsnet: page h=%d" % (end + FOOT_H + PAD)] + ["qsnet: box k=%d x=%d y=%d w=%d h=%d" % ((k,) + b) for k, b in boxes.items()]


def selftest():
    good = check_page(made_up(), 1)
    if good.failed:
        print("\n".join(good.lines))
        return 1
    broken = {"a list slid under the header": check_page(made_up(first_y=20), 1),
              "networks without a gap": check_page(made_up(gap=0), 1),
              "a cut off last row": check_page(made_up(foot_h=FOOT_H + 12), 1),
              "a name drawn twice": check_names(["Fake-00", "Fake-00"])}
    for what, j in broken.items():
        print(("OK    refused: " if j.failed else "FAIL  accepted: ") + what)
    return int(not all(j.failed for j in broken.values()))


def main(argv):
    if argv == ["selftest"]:
        return selftest()
    text = open(argv[1], "rb").read().decode("latin1").splitlines()
    if argv[0] == "names":
        j = check_names([w.strip() for w in text])
    else:
        sc = 1.5 if argv[2] == "15" else int(argv[2])
        j = {"page": check_page, "list": check_list}[argv[0]](text, sc)
    print("\n".join(j.lines))
    return int(j.failed)


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in ("page", "list", "names", "selftest"):
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1:]))
