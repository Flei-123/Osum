#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re, sys

serial = sys.argv[1]
raw = open(serial, "rb").read().decode("latin1")
CTL = re.compile(r"^settings: controls page=(\d+) n=(\d+)$", re.M)
TP = re.compile(r"^settings: touchpad ((?:\d+,){28}\d+) i=(\d+) ok=(\d)", re.M)
RECT = re.compile(r"settings: rect name=(\w+) ")
PAGE = 30
NAMES = ("tptap", "tptap2", "tpdrag", "tpcorner", "tpscroll", "tpmom", "tppinch", "tpspd", "tptyp", "tpon", "tpedge", "tplock",
         "tpleave", "tpcur", "tpreset", "tpsens", "tpzone", "tpdir", "tpsw3", "tpsw4", "tptap3", "tptap4",
         "tpx0", "tpx1", "tpx2", "tpx3", "tpx4", "tpx5", "tprel0", "tprel1")
# Controls (not navigation) on the page: collapsed at start, one more block per opened expander, the same without Taps at the end.
CONTROLS_START = 18
CONTROLS_PEAK = 39
CONTROLS_AFTER_CLOSE = 31
GREYED_MIN = 22


def rows(txt):
    return [([int(x) for x in m.group(1).split(",")], int(m.group(2)), int(m.group(3))) for m in TP.finditer(txt)]


CAPS = re.compile(r"^settings: caps off id=(\d+) cap=touchpad why=(\S.*)$", re.M)


def no_pad(txt):
    """The guest has no touchpad (QEMU): the opened page must grey its controls with a reason and store nothing."""
    return len({m.group(1) for m in CAPS.finditer(txt)}) >= GREYED_MIN


def ctl_series(txt):
    return [int(m.group(2)) for m in CTL.finditer(txt) if int(m.group(1)) == PAGE]


def judge_common(txt, res):
    def ok(c, m):
        res.append((bool(c), m))

    ctl = ctl_series(txt)
    ok(ctl and ctl[0] == CONTROLS_START, "collapsed page has %d controls (%s)" % (CONTROLS_START, ctl[:1]))
    ok(ctl and max(ctl) == CONTROLS_PEAK, "all expanders open: %d controls (%s)" % (CONTROLS_PEAK, max(ctl or [0])))
    ok(ctl and ctl[-1] == CONTROLS_AFTER_CLOSE, "closing Taps drops the page to %d controls (%s)" % (CONTROLS_AFTER_CLOSE, ctl[-1:]))
    names = set(RECT.findall(txt))
    for n in NAMES:
        ok(n in names, "control rect %s reported" % n)
    ok(not re.search(r"CRASH|EXCEPTION", txt), "no crash lines")


def judge_no_pad(txt):
    res = []
    judge_common(txt, res)
    ids = {m.group(1) for m in CAPS.finditer(txt)}
    res.append((len(ids) >= GREYED_MIN, "%d controls greyed without a touchpad (>= %d)" % (len(ids), GREYED_MIN)))
    res.append((all(not m.group(2).startswith("caps.why.") for m in CAPS.finditer(txt)), "every greyed control carries its reason text"))
    res.append((not rows(txt), "clicks on greyed controls store nothing (no `settings: touchpad ... ok=` line)"))
    return res


def judge(txt):
    if no_pad(txt):
        return judge_no_pad(txt)
    res = []
    judge_common(txt, res)
    r = rows(txt)
    by = {}
    for v, i, o in r:
        by.setdefault(i, []).append((v, o))
    res.append((len(r) >= 2, "two changes reported (%d)" % len(r)))
    res.append((0 in by and by[0][-1][0][0] == 0, "tap toggled off (i=0)"))
    res.append((28 in by and 10 <= by[28][-1][0][28] <= 400 and by[28][-1][0][28] != 100,
                "cursor speed slider click sets a new value in 10..400 (%s)" % (by.get(28, [])[-1:],)))
    res.append((r and r[-1][0][0] == 0 and r[-1][0][28] != 100, "last line carries both changes together (%s)" % (r[-1:],)))
    res.append((r and all(o == 1 for _, _, o in r), "every change stored (ok=1: bus or file)"))
    res.append((r and all(len(v) == 29 and all(x >= 0 for x in v) for v, _, _ in r), "29 sane values per line"))
    res.append((r and all(x in (0, 1) for v, _, _ in r for x in v[:8]), "toggles are 0 or 1"))
    return res


def main():
    res = judge(raw)
    for c, m in res:
        print("  %s  %s" % ("OK  " if c else "FAIL", m))
    bad = sum(1 for c, _ in res if not c)
    ok_n = len(res) - bad
    if no_pad(raw):
        doctored = {
            "a store line appears": raw + "\nsettings: touchpad " + ",".join(["1"] * 29) + " i=0 ok=1\n",
            "greying missing": CAPS.sub("", raw),
            "reason missing": re.sub(r"(cap=touchpad why=)\S.*", r"\g<1>caps.why.touchpad", raw),
            "page too small": CTL.sub(lambda m: "settings: controls page=%s n=3" % m.group(1), raw),
        }
    else:
        doctored = DOCTORED_PAD(raw)
    for name, d in doctored.items():
        if all(c for c, _ in judge(d)):
            print("  FAIL  counter-proof not red: %s" % name)
            bad += 1
        else:
            print("  OK    counter-proof red: %s" % name)
            ok_n += 1
    print("SETTINGSTP: %d passed, %d failed" % (ok_n, bad))
    sys.exit(1 if bad else 0)


def DOCTORED_PAD(raw):
    return {
        "no touchpad lines": "\n".join(l for l in raw.splitlines() if not l.startswith("settings: touchpad ")),
        "store failed": re.sub(r"( i=\d+ ok=)1", r"\g<1>0", raw),
        "tap stays on": re.sub(r"(settings: touchpad )0,", r"\g<1>1,", raw),
        "cursor default": re.sub(r"(settings: touchpad (?:\d+,){28})\d+", r"\g<1>100", raw),
        "no cursor rect": raw.replace("settings: rect name=tpcur ", "settings: rect name=zzz "),
        "page too small": CTL.sub(lambda m: "settings: controls page=%s n=3" % m.group(1), raw),
    }


main()
