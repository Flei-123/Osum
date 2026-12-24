#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Host side of the x11 gate: real keyboard and mouse input over the QEMU monitor, one step per line the guest prints.

  drive.py <serial log> <monitor socket> <out dir>
"""
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(ROOT, "tools", "themestore"))
import click

WINDOW = re.compile(r"wayd: window c=(\d+) x=(\d+) y=(\d+) inx=(\d+) iny=(\d+) w=(\d+) h=(\d+)")
INSET = 6  # pixels inside a corner that a newer, cascaded window does not cover


class Guest:
    def __init__(self, serial, monitor, out):
        self.serial, self.monitor, self.out = serial, monitor, out

    def text(self):
        try:
            with open(self.serial, "rb") as handle:
                return handle.read().decode("latin-1")
        except FileNotFoundError:
            return ""

    def await_line(self, needle, seconds, after=0):
        deadline = time.time() + seconds
        while time.time() < deadline:
            if needle in self.text()[after:]:
                return True
            time.sleep(0.5)
        print("drive: timeout waiting for %r" % needle)
        return False

    def windows(self):
        return [tuple(int(v) for v in match.groups()) for match in WINDOW.finditer(self.text())]

    def send(self, commands):
        path = os.path.join(self.out, "monitor.cmds")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("\n".join(commands) + "\n")
        subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools", "wm", "monitor.py"), self.monitor, path, "0.2"],
                       stdout=subprocess.DEVNULL, check=False)

    def keys(self, *names):
        self.send(["sendkey " + name for name in names])

    def expect_after_keys(self, needle, *names):
        mark = len(self.text())
        self.keys(*names)
        return self.await_line(needle, 30, mark)

    def click_until(self, x, y, needle, attempts=3):
        """The relative mouse can drift under load, so a click that nobody saw is repeated."""
        for _ in range(attempts):
            mark = len(self.text())
            self.send(click.go(x, y) + ["warte 1", "mouse_button 1", "warte 0.3", "mouse_button 0"])
            if self.await_line(needle, 15, mark):
                return True
        return False

    def screenshot(self, name):
        self.send(["screendump " + os.path.join(self.out, name)])


def corner(window, far):
    """A screen point in the client area: near the top left, or near the bottom right."""
    _client, x, y, inx, iny, width, height = window
    if far:
        return x + inx + width - INSET, y + iny + height - INSET
    return x + inx + INSET, y + iny + INSET


def clipboard_steps(guest):
    wayland, x11 = guest.windows()[:2]
    guest.click_until(*corner(x11, True), "PROBE x11 click=1")
    guest.expect_after_keys("PROBE x11 key=a", "a")
    guest.expect_after_keys("PROBE x11 copied=from-x11", "y")
    guest.screenshot("x11-windows.ppm")
    guest.click_until(*corner(wayland, False), "PROBE wayland click=1")
    guest.expect_after_keys("PROBE wayland paste=", "p")
    guest.expect_after_keys("PROBE wayland copied=from-wayland", "y")
    guest.click_until(*corner(x11, True), "PROBE x11 click=1")
    guest.expect_after_keys("PROBE x11 paste=", "p")


def xterm_steps(guest):
    if not guest.await_line("PROBE xterm window", 300):
        return
    time.sleep(8)
    terminal = guest.windows()[2]
    point = corner(terminal, True)
    guest.send(click.go(*point) + ["warte 1", "mouse_button 1", "warte 0.3", "mouse_button 0"])
    time.sleep(2)
    guest.expect_after_keys("PROBE xterm typed=", "h", "e", "l", "l", "o", "ret")
    if guest.await_line("PROBE xterm tracking", 30):
        time.sleep(3)
        guest.click_until(*point, "PROBE xterm mouse=")
    time.sleep(3)
    guest.screenshot("xterm.ppm")


def main():
    if len(sys.argv) != 4:
        print(__doc__)
        return 2
    guest = Guest(*sys.argv[1:])
    if not guest.await_line("PROBE x11 window", 1200):
        return 1
    time.sleep(8)
    clipboard_steps(guest)
    xterm_steps(guest)
    return 0


if __name__ == "__main__":
    sys.exit(main())
