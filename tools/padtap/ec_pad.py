# SPDX-License-Identifier: GPL-2.0-only
"""Fake Surface EC that plays scripted touchpad contact sequences into the running desktop.

Usage: ec_pad.py <socket> <serial.txt> <scenario>[@<seconds after desktop ready>] ...
Scenarios: twotap (two-finger tap), corner (press in the bottom right corner), onetap (one-finger tap).
The clock starts when the guest serial log shows the desktop is up, so scripts can be paced against a drehbuch.
"""
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sam"))
import ec
import ptp

READY_MARKERS = (b"taskbar: ready", b"launcher: ready")
FRAME_GAP_S = 0.02
TAP_HOLD_S = 0.09
CORNER_HOLD_S = 0.15
CORNER_X, CORNER_Y = 3900, 2700
CENTER_Y = 1200

# Each scenario is a list of (contacts, buttons, seconds the frame lasts); the last frame lifts everything.
SCENARIOS = {
    "twotap": [([(0, 1800, CENTER_Y), (1, 2300, CENTER_Y)], 0, TAP_HOLD_S), ([], 0, FRAME_GAP_S)],
    "onetap": [([(0, 1800, CENTER_Y)], 0, TAP_HOLD_S), ([], 0, FRAME_GAP_S)],
    "corner": [([(0, CORNER_X, CORNER_Y)], 1, CORNER_HOLD_S), ([], 0, FRAME_GAP_S)],
}


class PadEc(ec.Ec):
    def __init__(self, serial_path, plan):
        super().__init__("ptp")
        self.serial_path = serial_path
        self.plan = plan
        self.ready_at = None
        self.queue = []

    def desktop_ready(self):
        try:
            with open(self.serial_path, "rb") as f:
                data = f.read()
        except OSError:
            return False
        return any(m in data for m in READY_MARKERS)

    def expand(self, name, start):
        t = start
        for contacts, buttons, hold in SCENARIOS[name]:
            report = ptp.touch_report(contacts, buttons)
            frame_t = t
            while frame_t < t + hold:
                self.queue.append((frame_t, report))
                frame_t += FRAME_GAP_S
            t += hold

    def due_events(self, now):
        if not self.display_on or ec.IID_TOUCHPAD not in self.enabled:
            return []
        if self.ready_at is None:
            if not self.desktop_ready():
                return []
            self.ready_at = now
            for name, delay in self.plan:
                self.expand(name, now + delay)
            self.queue.sort(key=lambda item: item[0])
        out = []
        while self.queue and self.queue[0][0] <= now:
            out.append(self.event(ec.IID_TOUCHPAD, self.queue.pop(0)[1]))
        return out


def parse_plan(args):
    plan = []
    for arg in args:
        name, _, delay = arg.partition("@")
        plan.append((name, float(delay or 0)))
    return plan


if __name__ == "__main__":
    sock, serial, plan = sys.argv[1], sys.argv[2], parse_plan(sys.argv[3:])
    ec.Ec = lambda mode: PadEc(serial, plan)
    ec.serve(sock, "ptp")
