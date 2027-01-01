#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "fuilayout"))
import drive as fuidrive  # noqa: E402

USER = "tester"
# every window of the three programs opens at (60, 60); the server draws its title bar above the content
ORIGIN_X, ORIGIN_Y = 60, 94
TEXT_DX = 80
# rows of the field menu, measured from the point of the right click
MENU_DX = 58
MENU_ROW_DY = {"cut": 22, "copy": 58, "paste": 94, "selectall": 130}
# a spot of widgetdemo that the smaller scenedemo window does not cover
WIDGET_RAISE = (500, 200)
MEMO_POINT = (300, 220)
NOTEPAD_TEXT_POINT = (500, 300)
SETTLE_S = 1.5
LAUNCH_POLLS = 30
FIELD_BYTES = 255

WIDGET_RECT = re.compile(r"widgetdemo: rect id=(\d+) kind=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)")
SCENE_RECT = re.compile(r"scene: rect k=(\d+) (\d+) (\d+) (\d+) (\d+)")
FIELDS = re.compile(r"e1=\[(.*?)\] e2=\[(.*?)\]", re.S)
ENTRY = re.compile(r"scenedemo: entry=(.*)")
MEMO = re.compile(r"scenedemo: memo=(.*?)(?=\nscenedemo:|\nscene:|\Z)", re.S)
DIALOG = re.compile(r"widgetdemo: dlg state=\d+\s+text=(.*)")
CLIP = re.compile(r"xclip: text n=(\d+) ?(.*?)\n?\Z", re.S)


class Guest:
    def __init__(self, vm):
        self.vm = vm

    def run(self, command):
        return self.vm.odbc("exec", command)

    def mouse(self, point, button="left"):
        self.vm.odbc("input", "mouse", str(point[0]), str(point[1]), "--action", "move")
        time.sleep(0.4)
        self.vm.odbc("input", "mouse", str(point[0]), str(point[1]), "--button", button, "--action", "click")
        time.sleep(0.6)

    def key(self, name, mods=None):
        self.vm.odbc("input", "key", name, *(["--mods", mods] if mods else []))
        time.sleep(0.4)

    def type(self, value):
        self.vm.odbc("input", "text", value)
        time.sleep(0.6)

    def ctrl(self, letters):
        for letter in letters:
            self.key(letter, "ctrl")

    def menu(self, point, row):
        self.mouse(point, "right")
        self.mouse((point[0] + MENU_DX, point[1] + MENU_ROW_DY[row]))

    def clip_put(self, text):
        self.run("xclip put '%s'" % text)

    def clip_clear(self):
        self.run("xclip clear")

    def clip(self):
        time.sleep(SETTLE_S)
        m = CLIP.search(self.run("xclip text"))
        return m.group(2) if m and int(m.group(1)) > 0 else ""


class Program:
    def __init__(self, guest, name):
        self.guest = guest
        self.name = name
        self.log_path = "/tmp/clipapps-%s.log" % name

    def start(self, ready):
        fuidrive.stop_app(self.guest.vm, self.name)
        self.guest.run("su %s -c /bin/%s > %s 2>&1 &" % (USER, self.name, self.log_path))
        for _ in range(LAUNCH_POLLS):
            time.sleep(1)
            if ready in self.log():
                time.sleep(SETTLE_S)
                return
        raise RuntimeError("%s did not start: %s" % (self.name, self.log()[-300:]))

    def log(self):
        return self.guest.run("cat " + self.log_path)

    def last(self, pattern):
        time.sleep(SETTLE_S)
        found = pattern.findall(self.log())
        return found[-1] if found else None


def centre(rect, dx=TEXT_DX):
    x, y, w, h = rect
    return ORIGIN_X + x + min(dx, w // 2), ORIGIN_Y + y + h // 2


class Widgets(Program):
    def __init__(self, guest):
        super().__init__(guest, "widgetdemo")
        self.rects = {}

    def open(self):
        self.start("widgetdemo: rows")
        self.rects = {int(m[0]): tuple(map(int, m[1:])) for m in WIDGET_RECT.findall(self.log())}

    def entry(self, number):
        return centre(self.rects[2 + number])

    def field(self, number):
        found = self.last(FIELDS)
        return found[number - 1] if found else None

    def fill(self, number, text):
        self.guest.mouse(self.entry(number))
        self.guest.ctrl("a")
        self.guest.type(text)


class Scene(Program):
    def __init__(self, guest):
        super().__init__(guest, "scenedemo")
        self.rects = {}

    def open(self):
        self.start("scene: rect k=22")
        self.rects = {int(m[0]): tuple(map(int, m[1:])) for m in SCENE_RECT.findall(self.log())}

    def entry(self):
        return centre(self.rects[30])

    def secret(self):
        return centre(self.rects[31])

    def value(self):
        self.guest.key("Enter")
        found = self.last(ENTRY)
        return found.rstrip("\r") if found is not None else None


def across_programs(guest, a, b):
    a.open()
    guest.mouse(a.entry(1))
    guest.ctrl("ac")
    b.open()
    guest.mouse(b.entry())
    guest.ctrl("av")
    got = b.value()
    yield "Ctrl+C in one program, Ctrl+V in another", got == "CopyMe", got
    guest.mouse(b.entry())
    guest.ctrl("a")
    guest.type("FromB")
    guest.ctrl("ac")
    guest.mouse(WIDGET_RAISE)
    guest.mouse(a.entry(2))
    guest.ctrl("av")
    got = a.field(2)
    yield "and back", got == "FromB", got


def context_menu(guest, a, b):
    a.open()
    guest.clip_clear()
    guest.menu(a.entry(1), "selectall")
    guest.menu(a.entry(1), "copy")
    got = guest.clip()
    yield "right click menu: select all, copy", got == "CopyMe", got
    guest.menu(a.entry(2), "paste")
    got = a.field(2)
    yield "right click menu: paste", got == "CopyMe", got
    guest.menu(a.entry(2), "selectall")
    guest.menu(a.entry(2), "cut")
    got = (a.field(2), guest.clip())
    yield "right click menu: cut", got == ("", "CopyMe"), got
    b.open()
    guest.clip_put("sentinel")
    guest.menu(b.secret(), "selectall")
    guest.menu(b.secret(), "copy")
    guest.ctrl("acx")
    got = guest.clip()
    yield "a password field hands out nothing", got == "sentinel", got


def edges(guest, a, b):
    fuidrive.stop_app(guest.vm, "scenedemo")
    a.open()
    guest.clip_clear()
    guest.mouse(a.entry(1))
    guest.ctrl("av")
    got = a.field(1)
    yield "pasting an empty clipboard keeps the selected text", got == "CopyMe", got
    guest.clip_put("a" + "\u00e4" * 200)
    guest.mouse(a.entry(1))
    guest.ctrl("av")
    got = a.field(1) or ""
    expected = "a" + "\u00e4" * ((FIELD_BYTES - 1) // 2)
    yield "a long UTF-8 text is cut between characters", got == expected, "%d bytes" % len(got.encode())
    guest.run("echo one > /tmp/clipapps.txt; echo two >> /tmp/clipapps.txt; xclip putfile /tmp/clipapps.txt")
    guest.mouse(a.entry(1))
    guest.ctrl("av")
    got = a.field(1)
    yield "a one-line field takes the first line", got == "one", got


def dialog_field(guest, a, _b):
    a.open()
    guest.clip_clear()
    guest.mouse(centre(a.rects[9]))
    time.sleep(SETTLE_S)
    guest.ctrl("c")
    got = guest.clip()
    yield "dialog field: Ctrl+C copies the selected name", got == "CopyMe", got
    guest.clip_put("Renamed")
    guest.ctrl("v")
    guest.key("Enter")
    got = a.last(DIALOG)
    yield "dialog field: Ctrl+V replaces it", (got or "").rstrip() == "Renamed", got


def memo_field(guest, _a, b):
    fuidrive.stop_app(guest.vm, "widgetdemo")
    b.open()
    guest.run("echo one > /tmp/clipapps.txt; echo two >> /tmp/clipapps.txt; xclip putfile /tmp/clipapps.txt")
    guest.mouse(centre(b.rects[22], dx=20))
    guest.mouse(MEMO_POINT)
    guest.ctrl("v")
    # the first tab sits left of the second one; leaving the memo page prints the memo
    guest.mouse((ORIGIN_X + b.rects[21][0] - 20, ORIGIN_Y + b.rects[21][1] + b.rects[21][3] // 2))
    got = b.last(MEMO) or ""
    yield "memo: Ctrl+V inserts all lines", "one\ntwo" in got, repr(got)


def editor(guest, _a, _b):
    for name in ("widgetdemo", "scenedemo"):
        fuidrive.stop_app(guest.vm, name)
    pad = Program(guest, "notepad")
    guest.run("su %s -c /bin/notepad > %s 2>&1 &" % (USER, pad.log_path))
    time.sleep(8)
    guest.run("echo first > /tmp/clipapps.txt; echo second >> /tmp/clipapps.txt; xclip putfile /tmp/clipapps.txt")
    guest.mouse(NOTEPAD_TEXT_POINT)
    guest.ctrl("av")
    guest.clip_clear()
    guest.menu(NOTEPAD_TEXT_POINT, "selectall")
    guest.menu(NOTEPAD_TEXT_POINT, "copy")
    got = guest.clip()
    yield "editor: paste two lines, copy them through the menu", got.rstrip("\n") == "first\nsecond", repr(got)
    fuidrive.stop_app(guest.vm, "notepad")


SCENARIOS = (across_programs, context_menu, edges, dialog_field, memo_field, editor)


def run(guest):
    a, b = Widgets(guest), Scene(guest)
    only = os.environ.get("CLIPAPPS_ONLY", "").split(",")
    failures = 0
    for scenario in SCENARIOS:
        if only != [""] and scenario.__name__ not in only:
            continue
        try:
            for name, ok, detail in scenario(guest, a, b):
                print("  %s  %s (%s)" % ("OK  " if ok else "FAIL", name, detail), flush=True)
                failures += 0 if ok else 1
        except (RuntimeError, KeyError) as error:
            print("  FAIL  %s: %s" % (scenario.__name__, error), flush=True)
            failures += 1
    print("CLIPAPPS: %d failed" % failures)
    return 1 if failures else 0


def main():
    image, outdir = sys.argv[1], sys.argv[2]
    vm = fuidrive.boot(image, os.path.join(outdir, "vm"), "mid")
    try:
        if not fuidrive.login(vm):
            print("  FAIL  login")
            return 1
        return run(Guest(vm))
    finally:
        subprocess.run(["bash", fuidrive.QEMU_SH, "stop", os.path.join(outdir, "vm")], capture_output=True)


if __name__ == "__main__":
    sys.exit(main())
