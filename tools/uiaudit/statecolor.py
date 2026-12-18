#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Static ratchet: hover, pressed, selected and focus are drawn by ONE painter (kernel/user/fuiscene/fssurface.fi,
# reached from callbacks as `fuiscene.surface_flat` / `fuiscene.surface_body`). Outside fuiscene no file may colour a
# state itself: no hover/pressed theme colour (T_BTNHI, T_BTNDN), no focus colour (T_FOCUS), no raw read of the hover or
# pressed bit (TS_HOT, TS_DOWN), no direct focus ring call and no `render.radius_of` (fUi animates that radius with the
# state: hover +2, pressed -2; painters of states take `fssurface.rest_radius`).
# BASELINE lists the files that still do and how many lines; the count may only sink. A lower real count is red too, so
# the baseline gets lowered together with the fix.
#   python3 -I tools/uiaudit/statecolor.py <repo-root>      exit 1 when a finding exists
import glob
import os
import re
import sys

ROOT = sys.argv[1]
STATE = re.compile(r"T_BTNHI|T_BTNDN|\.T_FOCUS\b|fuiscene\.(?:TS_HOT|TS_DOWN)\b|fuiscene\.focus_ring\(|\bSF_HOT\b|\bSTATE_HOT\b|render\.radius_of\(")
OWNERS = ("kernel/user/fuiscene/", "kernel/user/fuiscene.fi", "kernel/user/uitheme/", "kernel/user/uitheme.fi")

# file -> (lines, reason). Remove an entry (or lower the count) when the file moves to the shared painter.
BASELINE = {
    "kernel/user/taskbar/tbhpaint.fi": (7, "taskbar buttons are drawn through the host bridge (fuib/uipaint), not the fuiscene painter (r1938)"),
    "kernel/user/taskbar/tbbarstate.fi": (7, "bar hover/pressed bookkeeping (tooltips, hover trace), no colour"),
    "kernel/user/camera/camshutter.fi": (2, "the shutter disc shrinks under hover/press: shape feedback, no colour"),
    "kernel/user/settings/setnavhit.fi": (2, "colour swatches: a wash would change the colour being picked; hover keeps a thin ring"),
    "kernel/user/fuib.fi": (2, "maps the theme tokens onto fUi's own hover/pressed colours of host windows"),
    "kernel/user/fuiapp.fi": (1, "glass field focus colour on the login screen"),
    "kernel/user/fuiapp/host/layout/hltext.fi": (1, "host-window text ring (fuib bridge)"),
    "kernel/user/uikit/uiicon.fi": (1, "icon palette entry, not a state painter"),
}


def count_file(path):
    hits = []
    with open(path, encoding="utf-8", errors="replace") as f:
        for no, text in enumerate(f, 1):
            if text.lstrip().startswith("//"):
                continue
            if STATE.search(text):
                hits.append(no)
    return hits


def main():
    findings = []
    seen = {}
    for path in sorted(glob.glob(ROOT + "/kernel/user/**/*.fi", recursive=True)):
        rel = os.path.relpath(path, ROOT)
        if rel.startswith(OWNERS):
            continue
        hits = count_file(path)
        if hits:
            seen[rel] = hits
    for rel, hits in seen.items():
        allowed = BASELINE.get(rel, (0, ""))[0]
        if len(hits) > allowed:
            findings.append("%s:%d colours a state itself (%d lines, baseline %d): use fuiscene.surface_flat / surface_body"
                            % (rel, hits[0], len(hits), allowed))
    for rel, (allowed, _why) in BASELINE.items():
        real = len(seen.get(rel, []))
        if real < allowed:
            findings.append("%s: only %d state lines left, lower the baseline from %d" % (rel, real, allowed))
    for line in findings:
        print("FINDING " + line)
    print("%d finding(s), %d file(s) on the baseline (%d lines)" % (
        len(findings), len(BASELINE), sum(v[0] for v in BASELINE.values())))
    return 1 if findings else 0


sys.exit(main())
