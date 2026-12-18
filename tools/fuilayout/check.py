#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import glob
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BASELINE = os.path.join(HERE, "baseline.tsv")
LINE = re.compile(r'^(\w+) win(\d+) (-?\d+),(-?\d+) (\d+)x(\d+) (\S+) "(.*)"$')
HEADER = re.compile(r"^# size=(\w+) app=(\S+) page=(.*)$")
CONTAINERS = {"window", "list", "table", "group", "tabpanel", "scroll", "tree", "menu", "toolbar", "listbox"}
FLAT_ROLES = {"separator"}
# Sized widgets that the container list above would hide from the edge check (a 660 px table in a 640 px column).
EDGE_ROLES = {"list", "table"}
MIN_OVERLAP_PX = 2
FOOTER_MIN_Y = 0.85
FOOTER_MIN_W = 0.8
NAV_MAX_X = 0.3
NAV_MIN_W = 0.15
NAV_MIN_STACK = 3
TOP_BAND = 6
TOP_SPAN = 40
NAV_ROLES = ("list", "table", "button")
HARD_RULES = ("overlap", "zero", "overflow", "jump")
RULES = HARD_RULES + ("clipped",)


def parse(text):
    head = {"size": "?", "app": "?", "page": "?"}
    nodes = []
    for line in text.splitlines():
        m = HEADER.match(line)
        if m:
            head = dict(zip(("size", "app", "page"), m.groups()))
            continue
        m = LINE.match(line)
        if m:
            role, win, x, y, w, h, state, name = m.groups()
            nodes.append({"role": role, "win": int(win), "x": int(x), "y": int(y), "w": int(w), "h": int(h), "name": name})
    return head, nodes


def intersect(a, b):
    ow = min(a["x"] + a["w"], b["x"] + b["w"]) - max(a["x"], b["x"])
    oh = min(a["y"] + a["h"], b["y"] + b["h"]) - max(a["y"], b["y"])
    return ow, oh


def describe(n):
    return '%s "%s" %d,%d %dx%d' % (n["role"], n["name"][:32], n["x"], n["y"], n["w"], n["h"])


def footer_top(win, leaves):
    best = None
    for n in leaves:
        inside = n["y"] + n["h"] <= win["h"]
        if n["role"] == "label" and inside and n["y"] >= win["h"] * FOOTER_MIN_Y and n["w"] >= win["w"] * FOOTER_MIN_W:
            if best is None or n["y"] + n["h"] > best["y"] + best["h"]:
                best = n
    return best


def is_overflow(n, win):
    return n["x"] < 0 or n["x"] + n["w"] > win["w"]


def is_clipped(n, win, footer):
    if n["y"] < 0 or n["y"] + n["h"] > win["h"]:
        return True
    return footer is not None and n is not footer and n["y"] + n["h"] > footer["y"]


def check_nodes(nodes):
    found = []
    wins = {n["win"]: n for n in nodes if n["role"] == "window"}
    leaves = [n for n in nodes if n["role"] not in CONTAINERS and n["role"] not in FLAT_ROLES]
    for n in nodes:
        win = wins.get(n["win"])
        if n["role"] in EDGE_ROLES and win and n["w"] > 0 and is_overflow(n, win):
            found.append(("overflow", describe(n)))
    visible = []
    seen = set()
    for n in leaves:
        ident = (n["role"], n["win"], n["x"], n["y"], n["w"], n["h"], n["name"])
        if ident in seen:
            continue
        seen.add(ident)
        if n["w"] <= 0 or n["h"] <= 0:
            found.append(("zero", describe(n)))
            continue
        win = wins.get(n["win"])
        footer = footer_top(win, [m for m in leaves if m["win"] == n["win"]]) if win else None
        if win and is_overflow(n, win):
            found.append(("overflow", describe(n)))
            continue
        if win and is_clipped(n, win, footer):
            found.append(("clipped", describe(n)))
            continue
        visible.append(n)
    for i, a in enumerate(visible):
        for b in visible[i + 1:]:
            if a["win"] != b["win"]:
                continue
            ow, oh = intersect(a, b)
            if ow >= MIN_OVERLAP_PX and oh >= MIN_OVERLAP_PX:
                found.append(("overlap", "%s  X  %s  (%dx%d px)" % (describe(a), describe(b), ow, oh)))
    return found


def nav_rect(nodes):
    """Wide items in the left third of the first window (nav buttons, nav list): the navigation of a multi-page app."""
    wins = [n for n in nodes if n["role"] == "window"]
    if not wins:
        return None
    win = wins[0]
    items = [n for n in nodes if n["win"] == win["win"] and n["role"] in NAV_ROLES and n["y"] > 0
             and n["x"] + n["w"] <= win["w"] * NAV_MAX_X and n["w"] >= win["w"] * NAV_MIN_W]
    if not items:
        return None
    left = min(n["x"] for n in items)
    items = [n for n in items if n["x"] == left]
    # A real navigation is a list/table or a stack of buttons; one or two buttons are page content.
    if len(items) < NAV_MIN_STACK and not any(n["role"] in ("list", "table") for n in items):
        return None
    return tuple(sorted((n["x"], n["y"], n["w"], n["h"]) for n in items))


def first_diff(rects, common):
    for have, want in zip(rects, common):
        if have != want:
            return have
    return rects[len(common):][:1] or common[len(rects):][:1]


def check_jump(pages):
    """pages: {page: nav rects}. Every page of one app and size must put the nav at the same place."""
    seen = {}
    for rect in pages.values():
        seen[rect] = seen.get(rect, 0) + 1
    if len(seen) < 2:
        return {}
    common = max(seen, key=lambda r: seen[r])
    return {page: [("jump", "nav %s instead of %s" % (first_diff(rect, common), common[:1]))] for page, rect in pages.items() if rect != common}


def check_top(nodes):
    """The content block next to a nav list/table starts at the nav's top edge (a centred row shifts it)."""
    found = []
    for win in [n for n in nodes if n["role"] == "window"]:
        inside = [n for n in nodes if n["win"] == win["win"] and n["role"] != "window" and n["w"] > 0]
        navs = [n for n in inside if n["role"] in ("list", "table") and n["x"] + n["w"] <= win["w"] * NAV_MAX_X
                and n["w"] >= win["w"] * NAV_MIN_W]
        for nav in navs:
            side = [n for n in inside if n["x"] >= nav["x"] + nav["w"] and nav["y"] - TOP_BAND <= n["y"] < nav["y"] + TOP_SPAN]
            if side and min(n["y"] for n in side) != nav["y"]:
                found.append(("jump", "content top %d, nav %s" % (min(n["y"] for n in side), describe(nav))))
    return found


def run_dirs(dirs):
    results = {}
    navs = {}
    nodes_total = 0
    for d in dirs:
        for path in sorted(glob.glob(os.path.join(d, "*.tree"))):
            head, nodes = parse(open(path, encoding="utf-8", errors="replace").read())
            nodes_total += len(nodes)
            key = "%s/%s/%s" % (head["size"], head["app"], head["page"])
            results[key] = check_nodes(nodes) + check_top(nodes)
            rect = nav_rect(nodes)
            if rect:
                navs.setdefault((head["size"], head["app"]), {})[head["page"]] = rect
    for (size, app), pages in navs.items():
        for page, found in check_jump(pages).items():
            results["%s/%s/%s" % (size, app, page)] += found
    return results, nodes_total


def read_baseline(path):
    base = {}
    if not os.path.exists(path):
        return base
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        if line and not line.startswith("#"):
            key, n = line.rsplit("\t", 1)
            base[key] = int(n)
    return base


def write_baseline(path, results):
    with open(path, "w", encoding="utf-8") as f:
        f.write("# size/app/page\tviolations (may only shrink)\n")
        for key in sorted(results):
            if hard(results[key]):
                f.write("%s\t%d\n" % (key, len(hard(results[key]))))


def hard(found):
    return [f for f in found if f[0] in HARD_RULES]


def report(results, nodes_total, base):
    counts = dict.fromkeys(RULES, 0)
    bad = 0
    for key in sorted(results):
        for rule, text in results[key]:
            counts[rule] += 1
            if rule in HARD_RULES:
                print("  VIOLATION %-8s %s: %s" % (rule, key, text))
        n = len(hard(results[key]))
        allowed = base.get(key, 0)
        if n > allowed:
            bad += 1
            print("  RATCHET %s: %d violations, allowed %d" % (key, n, allowed))
        elif n < allowed:
            print("  SHRUNK  %s: %d < baseline %d (run update)" % (key, n, allowed))
    total = sum(counts[r] for r in HARD_RULES)
    print("FUILAYOUT: pages=%d nodes=%d overlap=%d zero=%d overflow=%d jump=%d clipped=%d violations=%d ratchet_failures=%d"
          % (len(results), nodes_total, counts["overlap"], counts["zero"], counts["overflow"], counts["jump"], counts["clipped"], total, bad))
    return bad


def selftest():
    good = '# size=mid app=t page=g\nwindow win1 0,0 200x100 enabled "w"\nbutton win1 10,10 50x20 enabled "a"\nbutton win1 70,10 50x20 enabled "b"\n'
    bad = good + 'label win1 40,12 60x10 enabled "c"\nbutton win1 10,90 50x20 enabled "d"\nbutton win1 5,5 0x20 enabled "e"\nbutton win1 180,40 50x20 enabled "f"\ntable win1 100,30 150x40 enabled ""\n'
    ok = len(check_nodes(parse(good)[1])) == 0
    kinds = sorted({r for r, _ in check_nodes(parse(bad)[1])})
    ok = ok and kinds == ["clipped", "overflow", "overlap", "zero"]
    steady = {"a": ((4, 4, 90, 300),), "b": ((4, 4, 90, 300),)}
    moved = {"a": ((4, 4, 90, 300),), "b": ((4, 8, 90, 300),), "c": ((4, 4, 90, 300),)}
    ok = ok and not check_jump(steady) and sorted(check_jump(moved)) == ["b"]
    shifted = '# size=mid app=t page=g\nwindow win1 0,0 800x300 enabled "w"\nlist win1 8,8 200x280 enabled ""\nbutton win1 216,4 80x20 enabled "a"\n'
    ok = ok and not check_top(parse(shifted.replace("216,4", "216,8"))[1]) and len(check_top(parse(shifted)[1])) == 1
    print("FUILAYOUT selftest: %s" % ("ok" if ok else "FAILED " + str(kinds)))
    return 0 if ok else 1


def main():
    args = sys.argv[1:]
    if args and args[0] == "--selftest":
        return selftest()
    update = bool(args) and args[0] == "--update"
    dirs = args[1:] if update else args
    results, nodes_total = run_dirs(dirs)
    if update:
        write_baseline(BASELINE, results)
        print("FUILAYOUT: baseline written, %d pages with violations" % sum(1 for v in results.values() if hard(v)))
        return 0
    return 1 if report(results, nodes_total, read_baseline(BASELINE)) else 0


if __name__ == "__main__":
    sys.exit(main())
