#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""check_session.py <audit outdir>: judge a run of tools/popups/session.txt (signed-in session) by serial lines."""
import re
import sys

# window titles of popup windows and of the desktop's hidden menu host
POPUP_TITLES = {"menu", "tooltip", "dskh"}


def checks(serial):
    buttons = set(re.findall(r"taskbar: btn i=\d+ id=(\d+) .* t=(.*)", serial))
    switches = [int(n) for n in re.findall(r"wm: switcher open n=(\d+)", serial)]
    stray = sorted(title.strip() for _, title in buttons if title.strip() in POPUP_TITLES)
    before_apps = serial[:serial.find("popupdemo: rect")]
    return [
        ("the signed-in desktop opens its menu", "popup: geom" in before_apps),
        ("a menu and a tooltip of a session program opened",
         "popup: geom" in serial[len(before_apps):] and "tip: geom" in serial),
        ("the window server raised the session program's menu and tooltip",
         all(re.search(rf"wm: popup id=\d+ kind={kind}", serial[len(before_apps):]) for kind in (1, 2))),
        (f"the task bar never has a popup button {stray}", bool(serial) and not stray),
        (f"Alt+Tab holds the two programs only, with menu, tooltip and one minimised {switches}",
         len(switches) >= 3 and set(switches) == {2}),
    ]


def second_window_checks(serial):
    start = serial.find("popupsecond: rect")
    later = serial[start:] if start >= 0 else ""
    own_menu = later[:later.find("popup: closed")]
    picked = re.findall(r"popupdemo: pick=\d+ win=(\d+)", later)
    second = re.search(r"popupdemo: second=(\d+)", serial)
    want = [second.group(1) if second else "?", "0"]
    return [
        ("the server raised the menu of the second window", 
         bool(re.search(r"wm: popup id=\d+ kind=1", own_menu))),
        ("the server raised the tooltip of the second window", bool(re.search(r"wm: popup id=\d+ kind=2", later))),
        (f"keys pick in the menu of the second window, then of the first again {picked}",
         picked == want),
    ]


def attack_checks(serial):
    # layer 1 is the normal one; a popup still raised reports 4 (menu) or 6 (tooltip)
    def state(what):
        found = re.search(rf"popupattack: {what} layer=(\d+) hidden=(\d+)", serial)
        return found.groups() if found else None

    def refused(what):
        found = re.search(rf"popupattack: {what} rc=(\d+)", serial)
        return bool(found) and found.group(1) != "0"

    brought_back = [(name, state(name)) for name in ("hidden-menu", "armed-tip", "armed-menu")]
    keys_up, keys_left = state("keys-up"), state("keys-left")
    return [(f"attack: {name} comes back on the normal layer {got}", got == ("1", "0"))
            for name, got in brought_back] + [
        ("attack: a new menu without the focus is refused", refused("retry")),
        ("attack: the program cannot set the menu layer itself", refused("relayer")),
        (f"attack: a menu that was clicked goes with the focus {keys_up} -> {keys_left}",
         keys_up == ("4", "0") and keys_left == ("1", "1")),
        (f"attack: a desktop-layer window nobody pressed gets no menu above programs {state('desk-menu')}",
         bool(state("desk-menu")) and state("desk-menu")[0] == "1"),
        ("attack: a program cannot raise a window by id", refused("raise")),
    ]


def main():
    try:
        serial = open(f"{sys.argv[1]}/serial.txt", errors="replace").read()
        results = checks(serial) + second_window_checks(serial) + attack_checks(serial)
    except (OSError, IndexError) as error:
        results = [(f"evidence missing: {error}", False)]
    for name, ok in results:
        print(f"{'PASS' if ok else 'FAIL'}  session: {name}")


if __name__ == "__main__":
    main()
