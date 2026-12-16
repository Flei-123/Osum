#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

PKG_ROUTE = "settings://apps/xremote"
APPS_ROUTE = "settings://apps"
PKG_CRUMBS = 3
NAV_LINE = re.compile(r"settings: nav route=(\S+) page=(\d+) crumbs=(\d+) ")
PKG_TAB_RECT = re.compile(r"settings: rect name=ptaba\b")

passed = 0
failed = 0


def check(cond, msg):
    global passed, failed
    if cond:
        passed += 1
        print("  OK    " + msg)
    else:
        failed += 1
        print("  FAIL  " + msg)


def read(path):
    with open(path, "rb") as f:
        return f.read().decode("latin1")


def nav_routes(text):
    return [(m.group(1), int(m.group(3))) for m in NAV_LINE.finditer(text)]


def index_after(names, wanted, start):
    for i in range(start, len(names)):
        if names[i] == wanted:
            return i
    return -1


def judge_with(text):
    routes = nav_routes(text)
    names = [r for r, _ in routes]
    apps = index_after(names, APPS_ROUTE, 0)
    opened = index_after(names, PKG_ROUTE, apps + 1) if apps >= 0 else -1
    back = index_after(names, APPS_ROUTE, opened + 1) if opened >= 0 else -1
    direct = index_after(names, PKG_ROUTE, back + 1) if back >= 0 else -1
    check(apps >= 0, "Apps page reached")
    check(bool(PKG_TAB_RECT.search(text)), "Apps page lists the package entry (Remote control)")
    check(opened >= 0, "click on the entry opens " + PKG_ROUTE)
    check(opened >= 0 and routes[opened][1] == PKG_CRUMBS, "breadcrumb Settings > Apps > Remote control (3 crumbs)")
    check(back >= 0, "Back returns to Apps")
    check(direct >= 0, "deep link target=" + PKG_ROUTE + " opens it directly")
    check("settings://privacy/xremote" not in text, "nothing of the package under Privacy")


def judge_without(text):
    names = [r for r, _ in nav_routes(text)]
    check(APPS_ROUTE in names, "no package: Apps page reached")
    check(PKG_ROUTE not in names, "no package: no entry route")
    check(not PKG_TAB_RECT.search(text), "no package: no entry rectangle")


def judge_old(text):
    names = [r for r, _ in nav_routes(text)]
    check(PKG_ROUTE not in names, "old main: package page not reachable under Apps")


def main():
    out = sys.argv[1]
    judge_with(read(os.path.join(out, "with", "run", "serial.txt")))
    judge_without(read(os.path.join(out, "without", "run", "serial.txt")))
    if len(sys.argv) > 2:
        judge_old(read(os.path.join(out, "old", "run", "serial.txt")))
    print("SETTINGSAPPS: %d passed, %d failed" % (passed, failed))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
