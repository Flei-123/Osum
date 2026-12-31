#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""fxmenucheck.py <outdir>: judge a run of tools/linuxapps/fxmenu.sh by serial lines and screenshots."""
import re
import sys

from PIL import Image, ImageChops

RING = 3
# a pixel this dark in every channel counts as black
BLACK = 30
# a soft shadow darkens the almost black desktop by a few steps only; a black border by all of it
SHADOW = 10
# share of changed pixels from which two shots of a rectangle show different things
CHANGED = 0.02


def serial(out):
    return open(f"{out}/ser.clean", errors="replace").read()


def segments(out):
    """Serial text between one mark of the driver and the next."""
    lines = serial(out).split("\n")
    words = open(f"{out}/marks.txt").read().split()
    marks = [(words[i + 1], int(words[i + 2])) for i in range(0, len(words), 3)]
    return {name: "\n".join(lines[start:end]) for (name, start), (_, end) in zip(marks, marks[1:])}


def popup_rect(text):
    found = re.findall(r"wayd: popup win c=0 x=(\d+) y=(\d+) w=(\d+) h=(\d+)", text)
    return tuple(int(v) for v in found[-1]) if found else None


def image(out, name):
    return Image.open(f"{out}/{name}.ppm").convert("RGB")


def changed(out, a, b, rect):
    x, y, w, h = rect
    box = (x, y, x + w, y + h)
    diff = ImageChops.difference(image(out, a).crop(box), image(out, b).crop(box)).convert("L")
    return sum(diff.histogram()[8:]) / max(1, w * h)


def black_ring(out, base, shot, rect):
    """Pixels on the edge of the popup window that turned black with the popup."""
    x, y, w, h = rect
    now, before = image(out, shot), image(out, base)
    count = 0
    for px in range(x, min(x + w, now.width)):
        for py in range(y, min(y + h, now.height)):
            edge = px < x + RING or px >= x + w - RING or py < y + RING or py >= y + h - RING
            dark = max(now.getpixel((px, py)))
            if edge and dark < BLACK and max(before.getpixel((px, py))) - dark > SHADOW:
                count += 1
    return count


def raised(text):
    # Firefox opens its menus without a grab here (kind 3): they rise, the keys stay at its window
    return bool(re.search(r"wm: popup id=\d+ kind=[13]", text))


def drawn_rect(out, before, after):
    """Where a popup appeared, for those wayd prints no rectangle of. The context menu opens in the left half; the
    right half holds the task bar's clock, which changes on its own."""
    old, new = image(out, before), image(out, after)
    left = (0, 0, old.width // 2, old.height)
    diff = ImageChops.difference(old.crop(left), new.crop(left)).convert("L")
    box = diff.point(lambda v: 255 if v >= 8 else 0).getbbox()
    return (box[0], box[1], box[2] - box[0], box[3] - box[1]) if box else None


def menu_checks(out, name, rect, base, shot):
    yield f"{name}: it is on the screen {rect}", rect is not None and changed(out, base, shot, rect) > CHANGED
    if rect is None:
        return
    yield f"{name}: no black border", black_ring(out, base, shot, rect) == 0
    yield f"{name}: arrow keys move its highlight", changed(out, shot, f"{shot}-key", rect) > 0.001


def overlap_check(out, name, rect):
    bar_top = min(int(y) for y in re.findall(r"taskbar: island \d x=\d+ y=(\d+)", serial(out)))
    yield f"{name}: it reaches into the task bar's rows (bar at y={bar_top})", \
        rect is not None and rect[1] + rect[3] > bar_top


def focus_checks(out):
    everything = serial(out)
    buttons = set(re.findall(r"taskbar: btn i=\d+ id=(\d+)", everything))
    popups = set(re.findall(r"wm: popup id=(\d+)", everything))
    switches = [int(n) for n in re.findall(r"wm: switcher open n=(\d+)", everything)]
    yield f"no popup has a task bar button (buttons {sorted(buttons)}, popups {sorted(popups)})", \
        bool(popups) and not buttons & popups
    yield f"Alt+Tab holds the windows of the task bar only {switches}", \
        bool(switches) and set(switches) == {len(buttons)}


def checks(out):
    part = segments(out)
    app = popup_rect(part["app"])
    yield "app menu: the server raised it", raised(part["app"])
    yield from menu_checks(out, "app menu", app, "base", "app")
    yield from overlap_check(out, "app menu", app)
    yield "app menu: Escape closes it", app is not None and changed(out, "base", "app-esc", app) < CHANGED
    context = drawn_rect(out, "context-base", "context")
    yield "context menu: the server raised it", raised(part["context"])
    yield from menu_checks(out, "context menu", context, "context-base", "context")
    yield from overlap_check(out, "context menu", context)
    yield "context menu: switching away dismisses it", "wm: popup dismissed" in part["context-switch"]
    again = drawn_rect(out, "context-again-base", "context-again")
    yield "a click beside the context menu closes it", \
        again is not None and changed(out, "context-again-base", "context-beside", again) < CHANGED
    yield from focus_checks(out)


def main():
    try:
        results = list(checks(sys.argv[1]))
    except (OSError, IndexError, KeyError, ValueError) as error:
        results = [(f"evidence missing: {error!r}", False)]
    for name, ok in results:
        print(f"{'PASS' if ok else 'FAIL'}  fxmenu: {name}")


if __name__ == "__main__":
    main()
