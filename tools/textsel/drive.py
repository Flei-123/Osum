#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "fuilayout"))
import drive as fuidrive  # noqa: E402
from PIL import Image  # noqa: E402

STATE = re.compile(r"e1=\[(.*?)\] e2=\[(.*?)\]")
RECT = re.compile(r"widgetdemo: rect id=(\d+) kind=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)")
WINDOW_ORIGIN = re.compile(r"widgetdemo: win x=(\d+) y=(\d+)")
TITLE_BAR_PX = 34
ENTRY_ONE_ID = 3
ENTRY_TWO_ID = 4
TEXT_INSET_PX = 12
MID_WORD_PX = 30
PAST_TEXT_PX = 300
DRAG_SPAN_PX = 40
INPUT_SETTLE_S = 1.5
LAUNCH_POLLS = 20
HIGHLIGHT_MIN_PIXELS = 40
PIXEL_TOLERANCE = 12
SCREEN_PX = (1024, 768)
LOG = "/tmp/wd.txt"


class Demo:
    def __init__(self, vm):
        self.vm = vm
        self.entries = {}
        self.origin = (0, 0)

    def launch(self):
        fuidrive.stop_app(self.vm, "widgetdemo")
        self.vm.odbc("exec", "/bin/widgetdemo > %s 2>&1 &" % LOG)
        for _ in range(LAUNCH_POLLS):
            time.sleep(1)
            log = self.vm.odbc("exec", "cat " + LOG)
            if "widgetdemo: ready" in log:
                self.parse_geometry(log)
                return True
        return False

    def parse_geometry(self, log):
        m = WINDOW_ORIGIN.search(log)
        self.origin = (int(m.group(1)), int(m.group(2)) + TITLE_BAR_PX)
        for m in RECT.finditer(log):
            self.entries[int(m.group(1))] = tuple(int(v) for v in m.groups()[1:])

    def entry_box(self, entry_id):
        x, y, w, h = self.entries[entry_id]
        return (self.origin[0] + x, self.origin[1] + y, w, h)

    def point(self, entry_id, dx):
        x, y, _, h = self.entry_box(entry_id)
        return x + dx, y + h // 2

    def mouse(self, point, action):
        self.vm.odbc("input", "mouse", str(point[0]), str(point[1]), "--action", action)

    def click(self, point):
        self.mouse(point, "move")
        time.sleep(0.5)
        self.mouse(point, "click")

    def key(self, name, mods=None):
        args = ["input", "key", name] + (["--mods", mods] if mods else [])
        self.vm.odbc(*args)

    def text(self, value):
        self.vm.odbc("input", "text", value)

    def fields(self):
        time.sleep(INPUT_SETTLE_S)
        states = STATE.findall(self.vm.odbc("exec", "cat " + LOG))
        return states[-1] if states else ("?", "?")

    def shot(self):
        out = os.path.join(tempfile.mkdtemp(dir=self.vm.dir), "s.png")
        self.vm.odbc("shot", out, "--scale", "100")
        # odbd halves a picture that does not fit its buffer (photographic wallpaper); boxes are in screen pixels.
        return Image.open(out).convert("RGB").resize(SCREEN_PX, Image.NEAREST)


def changed_pixels(before, after, box):
    x, y, w, h = box
    count = 0
    a, b = before.load(), after.load()
    for py in range(y, y + h):
        for px in range(x, x + w):
            if any(abs(i - j) > PIXEL_TOLERANCE for i, j in zip(a[px, py], b[px, py])):
                count += 1
    return count


def scenarios(demo):
    def case(name, run, expect):
        demo.launch()
        got = run()
        return name, got == expect, "got %r want %r" % (got, expect)

    def double_click_word():
        demo.click(demo.point(ENTRY_ONE_ID, PAST_TEXT_PX))
        demo.mouse(demo.point(ENTRY_ONE_ID, MID_WORD_PX), "dblclick")
        demo.text("X")
        return demo.fields()[0]

    def drag_select():
        start = demo.point(ENTRY_ONE_ID, TEXT_INSET_PX)
        demo.mouse(start, "move")
        demo.mouse(start, "down")
        demo.mouse(demo.point(ENTRY_ONE_ID, TEXT_INSET_PX + DRAG_SPAN_PX), "move")
        demo.mouse(demo.point(ENTRY_ONE_ID, TEXT_INSET_PX + DRAG_SPAN_PX), "up")
        demo.text("Q")
        first = demo.fields()[0]
        rest = first[1:]  # how many letters the drag covers depends on the font
        cut = first.startswith("Q") and 0 < len(rest) < len("CopyMe") and "CopyMe".endswith(rest)
        return True if cut else first

    def shift_arrows():
        demo.click(demo.point(ENTRY_ONE_ID, PAST_TEXT_PX))
        demo.key("Left", "shift")
        demo.key("Left", "shift")
        demo.key("Backspace")
        return demo.fields()[0]

    def delete_word():
        demo.click(demo.point(ENTRY_ONE_ID, PAST_TEXT_PX))
        demo.text(" two")
        demo.key("Backspace", "ctrl")
        return demo.fields()[0]

    def copy_paste():
        demo.click(demo.point(ENTRY_ONE_ID, PAST_TEXT_PX))
        demo.key("a", "ctrl")
        demo.key("c", "ctrl")
        demo.click(demo.point(ENTRY_TWO_ID, TEXT_INSET_PX))
        demo.key("v", "ctrl")
        return demo.fields()[1]

    def cut_all():
        demo.click(demo.point(ENTRY_ONE_ID, PAST_TEXT_PX))
        demo.key("a", "ctrl")
        demo.key("x", "ctrl")
        return demo.fields()[0]

    yield case("double click selects the word, typing replaces it", double_click_word, "X")
    yield case("drag selects, typing replaces the selection", drag_select, True)
    yield case("Shift+Left x2 selects, Backspace deletes it", shift_arrows, "Copy")
    yield case("Ctrl+Backspace deletes the word before the cursor", delete_word, "CopyMe ")
    yield case("Ctrl+A, Ctrl+C, Ctrl+V into the second entry", copy_paste, "CopyMe")
    yield case("Ctrl+A, Ctrl+X empties the entry", cut_all, "")
    yield highlight_case(demo)


def highlight_case(demo):
    demo.launch()
    box = demo.entry_box(ENTRY_ONE_ID)
    demo.click(demo.point(ENTRY_ONE_ID, PAST_TEXT_PX))
    plain = demo.shot()
    demo.key("Left", "shift")
    demo.key("Left", "shift")
    time.sleep(INPUT_SETTLE_S)
    selected = demo.shot()
    demo.key("Right")
    time.sleep(INPUT_SETTLE_S)
    collapsed = demo.shot()
    drawn = changed_pixels(plain, selected, box)
    gone = changed_pixels(selected, collapsed, box)
    ok = drawn >= HIGHLIGHT_MIN_PIXELS and gone >= HIGHLIGHT_MIN_PIXELS
    return ("selection highlight is drawn and removed again", ok, "drawn %d px, removed %d px" % (drawn, gone))


def main():
    image, outdir = sys.argv[1], sys.argv[2]
    vm = fuidrive.boot(image, os.path.join(outdir, "vm"), "mid")
    try:
        if not fuidrive.login(vm):
            print("  FAIL  login")
            return 1
        failures = 0
        for name, ok, detail in scenarios(Demo(vm)):
            print("  %s  %s (%s)" % ("OK  " if ok else "FAIL", name, detail), flush=True)
            failures += 0 if ok else 1
        print("TEXTSEL: %d failed" % failures)
        return 1 if failures else 0
    finally:
        subprocess.run(["bash", fuidrive.QEMU_SH, "stop", vm.dir], capture_output=True)


if __name__ == "__main__":
    sys.exit(main())
