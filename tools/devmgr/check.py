#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

CL_INPUT = 4
CL_BATTERY = 7


def verdict(name, cond, note=""):
    print("CHECK %s %s %s" % (name, "ok" if cond else "fail", note))


def lines(serial):
    return [m.group(1).strip() for m in re.finditer(r"devmgr: ([^\r\n]*)", serial)]


def class_counts(evs):
    return [(int(m.group(1)), int(m.group(2))) for m in (re.match(r"class (\d+) count=(\d+)", e) for e in evs) if m]


def rows(evs):
    out = []
    for e in evs:
        m = re.match(r"row r=(\d+) class=(\d+) name=(.*?) ids=(\S+) drv=(\S+) src=(\d+) status=(\d+)", e)
        if m:
            out.append({"class": int(m.group(2)), "ids": m.group(4), "drv": m.group(5), "src": int(m.group(6)), "status": int(m.group(7))})
    return out


def last_rows(evs, ids):
    found = [r for r in rows(evs) if r["ids"] == ids]
    return found[-1] if found else None


def input_counts(evs):
    return [n for c, n in class_counts(evs) if c == CL_INPUT]


def common(evs):
    counts = class_counts(evs)
    verdict("ready_line", "ready" in evs)
    verdict("no_surface_absent", "no surface" not in evs)
    verdict("classes_listed", len({c for c, _ in counts}) == 9, str(counts[:9]))
    verdict("battery_hidden", all(n == 0 for c, n in counts if c == CL_BATTERY))
    verdict("net_row_present", any(r["class"] == 0 and r["ids"] == "8086:100e" for r in rows(evs)))


def scene_main(evs):
    common(evs)
    verdict("select_edu", "sel 1234:11e8" in evs)
    verdict("bind_ok", "action bind result=0" in evs, str([e for e in evs if e.startswith("action")]))
    edu = last_rows(evs, "1234:11e8")
    verdict("edu_bound_from_store", edu is not None and edu["src"] == 2 and edu["drv"] != "none", str(edu))
    verdict("select_builtin", "sel 8086:100e" in evs)
    verdict("release_builtin_refused", "action release result=2" in evs, str([e for e in evs if e.startswith("action")]))
    e1000 = last_rows(evs, "8086:100e")
    verdict("builtin_unchanged", e1000 is not None and e1000["src"] == 1 and e1000["drv"] == "e1000", str(e1000))


def scene_hot(evs):
    common(evs)
    series = input_counts(evs)
    verdict("hot_plug_row_added", len(series) >= 2 and max(series) > series[0], str(series))
    verdict("hot_unplug_reported", sum(1 for e in evs if e.startswith("changed devices=")) >= 2, str([e for e in evs if e.startswith("changed")]))


def scene_de(evs):
    common(evs)
    verdict("de_class_text", any(e.startswith("class 0 ") and e.endswith("text=Netzwerk") for e in evs))
    verdict("de_title", "title=Ger\u00e4te-Manager" in evs or "title=Ger\u00c3\u00a4te-Manager" in evs, str([e for e in evs if e.startswith("title=")]))


def main():
    serial = open(sys.argv[2], "rb").read().decode("latin-1")
    evs = lines(serial)
    {"main": scene_main, "hot": scene_hot, "de": scene_de}[sys.argv[1]](evs)


main()
