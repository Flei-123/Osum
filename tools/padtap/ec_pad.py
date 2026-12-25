# SPDX-License-Identifier: GPL-2.0-only
"""Fake Surface EC that plays scripted touchpad contact sequences into the running desktop.

Usage: ec_pad.py <socket> <serial.txt> <scenario> ...
Scenarios: twotap (two-finger tap), corner (press in the bottom right corner), onetap (one-finger tap),
taphold (tap, then put the finger down again, hold and slide right = tap-and-drag), twoscroll (two fingers move
down together = vertical scroll, used by tools/padscroll), volswipe (three fingers move down, then part of the way
back up within one touch, used by tools/tbmedia), idle (does nothing; it only
consumes one Escape so the drehbuch can do something with the mouse before the next scenario).
The scenarios run one after another and are paced by the guest's own serial log, not by a wall clock: scenario N
starts SETTLE_S after the guest echoed the N-th Escape of the drehbuch (it closes the menu of the step before).
A wall clock drifted against the drehbuch on a loaded host; a contact landing right after an Escape is also
rejected as a palm (typing guard, 300 ms), which hid the first two-finger tap.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sam"))
import ec
import ptp

ESCAPE_MARKER = b"key: ^["
SETTLE_S = 1.0  # longer than the typing guard of the gesture machine and the menu close animation
FRAME_GAP_S = 0.02
TAP_HOLD_S = 0.09
CORNER_HOLD_S = 0.15
CORNER_X, CORNER_Y = 3900, 2700
CENTER_Y = 1200
TAP_GAP_S = 0.1  # lift between the tap and the held touch: well inside the 300 ms tap-and-drag window
HOLD_BEFORE_SLIDE_S = 0.3
SLIDE_FRAMES = 12
SLIDE_STEP = 80
SLIDE_FRAME_S = 0.03
SWIPE_TOP_Y, SWIPE_BOTTOM_Y, SWIPE_BACK_Y = 400, 2400, 1400
SWIPE_STEP = 50  # per frame: less than one volume step, so every step arrives on its own

# Each scenario is a list of (contacts, buttons, seconds the frame lasts); the last frame lifts everything.
def tap_hold_slide():
    """Tap, lift, touch again and hold, then slide right and lift."""
    frames = [([(0, 1800, CENTER_Y)], 0, TAP_HOLD_S), ([], 0, TAP_GAP_S),
              ([(0, 1800, CENTER_Y)], 0, HOLD_BEFORE_SLIDE_S)]
    for step in range(1, SLIDE_FRAMES + 1):
        frames.append(([(0, 1800 + step * SLIDE_STEP, CENTER_Y)], 0, SLIDE_FRAME_S))
    frames.append(([], 0, FRAME_GAP_S))
    return frames


def two_finger_scroll():
    """Two fingers side by side move down together, then lift (a vertical two-finger scroll)."""
    frames = []
    for step in range(SLIDE_FRAMES + 1):
        y = CENTER_Y + step * SLIDE_STEP
        frames.append(([(0, 1800, y), (1, 2300, y)], 0, SLIDE_FRAME_S))
    frames.append(([], 0, FRAME_GAP_S))
    return frames


def three_finger_volume_swipe():
    """Three fingers move down, then half of the way up again, then lift."""
    path = list(range(SWIPE_TOP_Y, SWIPE_BOTTOM_Y + 1, SWIPE_STEP))
    path += range(SWIPE_BOTTOM_Y, SWIPE_BACK_Y - 1, -SWIPE_STEP)
    # One report per position: the guest drains the emulated UART 16 bytes per poll, so repeats only add backlog.
    frames = [([(0, 1200, y), (1, 1800, y), (2, 2400, y)], 0, FRAME_GAP_S) for y in path]
    frames.append(([], 0, FRAME_GAP_S))
    return frames


SCENARIOS = {
    "twotap": [([(0, 1800, CENTER_Y), (1, 2300, CENTER_Y)], 0, TAP_HOLD_S), ([], 0, FRAME_GAP_S)],
    "onetap": [([(0, 1800, CENTER_Y)], 0, TAP_HOLD_S), ([], 0, FRAME_GAP_S)],
    "corner": [([(0, CORNER_X, CORNER_Y)], 1, CORNER_HOLD_S), ([], 0, FRAME_GAP_S)],
    "taphold": tap_hold_slide(),
    "twoscroll": two_finger_scroll(),
    "volswipe": three_finger_volume_swipe(),
    "idle": [([], 0, FRAME_GAP_S)],
}


class PadEc(ec.Ec):
    def __init__(self, serial_path, plan):
        super().__init__("ptp")
        self.serial_path = serial_path
        self.plan = list(plan)
        self.queue = []
        self.played = 0
        self.settle_until = None

    def escapes_seen(self):
        try:
            with open(self.serial_path, "rb") as f:
                return f.read().count(ESCAPE_MARKER)
        except OSError:
            return 0

    def expand(self, name, start):
        t = start
        for contacts, buttons, hold in SCENARIOS[name]:
            report = ptp.touch_report(contacts, buttons)
            frame_t = t
            while frame_t < t + hold:
                self.queue.append((frame_t, report))
                frame_t += FRAME_GAP_S
            t += hold

    def advance(self, now):
        """Start the next scenario once the drehbuch's Escape for the previous step has settled."""
        if not self.plan:
            return
        if self.settle_until is None:
            if self.escapes_seen() > self.played:
                self.settle_until = now + SETTLE_S
            return
        if now >= self.settle_until:
            self.expand(self.plan.pop(0), now)
            self.played += 1
            self.settle_until = None

    def due_events(self, now):
        if not self.display_on or ec.IID_TOUCHPAD not in self.enabled:
            return []
        if not self.queue:
            self.advance(now)
        out = []
        while self.queue and self.queue[0][0] <= now:
            out.append(self.event(ec.IID_TOUCHPAD, self.queue.pop(0)[1]))
        return out


if __name__ == "__main__":
    sock, serial, plan = sys.argv[1], sys.argv[2], sys.argv[3:]
    ec.serve(sock, "ptp", make_ec=lambda _mode, _request_log: PadEc(serial, plan))
