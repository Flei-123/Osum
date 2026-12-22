#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Judges the serial log of the smoke boot.

    judge.py <serial.txt>   exit 0 when the desktop came up, both apps opened and nothing crashed
    judge.py --selftest     doctored logs must turn red (counter-proof that the checks can fail)
"""
import re
import sys

# WHY: a program that dies takes its window with it, so "no panic" alone would miss a crash behind a later repaint.
CRASH = re.compile(rb"^(panic:|user fault: ).*$", re.MULTILINE)
REQUIRED = (
    ("the start menu is ready", rb"^launcher: ready"),
    ("the start menu started Settings", rb"^launcher: start /apps/settings\.osp"),
    ("Settings laid out its window", rb"^settings: ready w="),
    ("Settings has its taskbar button", rb"^taskbar: btn i=\d+ .*t=Settings"),
    ("the start menu started the terminal", rb"^launcher: start /apps/terminal\.osp"),
    ("the terminal has its taskbar button", rb"^taskbar: btn i=\d+ .*t=Terminal"),
)
GOOD = b"""launcher: ready
launcher: start /apps/settings.osp/start pid=7
settings: ready w=1000 h=700
taskbar: btn i=0 id=23 x=88 y=4 w=132 h=32 hidden=0 focus=1 t=Settings
launcher: start /apps/terminal.osp/start pid=8
taskbar: btn i=1 id=24 x=228 y=4 w=132 h=32 hidden=0 focus=1 t=Terminal
"""


def judge(log):
    """Returns (ok, message) pairs."""
    results = [(re.search(pattern, log, re.MULTILINE) is not None, name) for name, pattern in REQUIRED]
    crashes = [m.group(0).decode(errors="replace")[:160] for m in CRASH.finditer(log)]
    results.append((not crashes, "no panic or user fault" + (": " + crashes[0] if crashes else "")))
    return results


def passes(log):
    return all(ok for ok, _ in judge(log))


def selftest():
    cases = [("a complete log passes", passes(GOOD))]
    for line in GOOD.splitlines(keepends=True):
        cases.append(("a log without '%s' fails" % line.decode().strip()[:44], not passes(GOOD.replace(line, b""))))
    cases.append(("a taskbar panic fails", not passes(GOOD + b"panic: integer overflow in 'u64 - u64' at x.fi\n")))
    cases.append(("a user fault fails", not passes(GOOD + b"user fault: page fault\n")))
    return [(ok, "judge self-test: " + name) for name, ok in cases]


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    if sys.argv[1] == "--selftest":
        results = selftest()
    else:
        with open(sys.argv[1], "rb") as handle:
            results = judge(handle.read())
    for ok, message in results:
        print(("  OK    " if ok else "  FAIL  ") + message)
    return 0 if all(ok for ok, _ in results) else 1


if __name__ == "__main__":
    sys.exit(main())
