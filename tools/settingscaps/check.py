#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Static + log checks of the Settings capability gate (see README.md)."""

import glob
import os
import re
import sys

MANIFEST = "kernel/user/settings.d/builtin.settings"
HWCAPS = "lib/shell/hwcaps.fi"
IDS = "kernel/user/settings/setids.fi"
MAPS = ("setcapin.fi", "setcapnet.fi", "setcapsys.fi")
FREE = "tools/settingscaps/free.txt"
EXPECT = "tools/settingscaps/expect.txt"
NAMES_RE = re.compile(r'cap_names:\s*\[u8;\s*\d+\]\s*=\s*"([^"]*)"')
TRACE_RE = re.compile(r"^settings: caps off id=(\d+) cap=([a-z0-9-]+) why=(.*)$", re.M)


def read(root, rel):
    with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
        return fh.read()


def cap_names(root):
    m = NAMES_RE.search(read(root, HWCAPS))
    return set(x for x in m.group(1).split("\\0") if x) if m else set()


def check_manifest(root, caps, errors):
    """Every operable manifest field says `needs <cap>` or `free` on the line before it."""
    pending = None
    page = "?"
    fields = 0
    for n, raw in enumerate(read(root, MANIFEST).splitlines(), 1):
        w = raw.split("#")[0].split()
        if not w:
            continue
        if w[0] == "page":
            page = w[1]
        elif w[0] == "needs" and len(w) == 2:
            if w[1] not in caps:
                errors.append("%s:%d needs unknown capability '%s'" % (MANIFEST, n, w[1]))
            pending = w[1]
        elif w[0] == "free":
            pending = "free"
        elif w[0] == "field" and len(w) >= 3:
            if w[2] != "status":
                fields += 1
                if pending is None:
                    errors.append("%s:%d page %s field %s has no `needs <cap>` or `free`" % (MANIFEST, n, page, w[1]))
            pending = None
    return fields


RANGE_RE = re.compile(r"id\s*>=\s*setids\.(K_[A-Za-z0-9_]+)\s*&&\s*id\s*<=\s*setids\.(K_[A-Za-z0-9_]+)")


def mapped_ids(root, values):
    """Ids named in the map files; `id >= setids.A && id <= setids.B` maps every id with a value in between."""
    found = set()
    for name in MAPS:
        text = read(root, "kernel/user/settings/" + name)
        found.update(re.findall(r"setids\.(K_[A-Za-z0-9_]+)", text))
        for lo, hi in RANGE_RE.findall(text):
            if lo in values and hi in values:
                found.update(k for k, v in values.items() if values[lo] <= v <= values[hi])
    return found


def check_ids(root, errors):
    """Every widget id of setids.fi is mapped to a capability or listed as 'needs nothing' in free.txt."""
    values = {k: int(v) for k, v in re.findall(r"^\s*const\s+(K_[A-Za-z0-9_]+)\s*:\s*u64\s*=\s*(\d+)", read(root, IDS), re.M)}
    ids = set(i for i in values if i != "K_COUNT" and not i.endswith("_SPAN"))
    mapped = mapped_ids(root, values)
    free = set()
    for n, raw in enumerate(read(root, FREE).splitlines(), 1):
        name = raw.split("#")[0].strip()
        if not name:
            continue
        if name not in ids:
            errors.append("%s:%d %s is not a widget id of setids.fi" % (FREE, n, name))
        if name in free:
            errors.append("%s:%d %s listed twice" % (FREE, n, name))
        if name in mapped:
            errors.append("%s:%d %s is mapped to a capability, remove it from the allowlist" % (FREE, n, name))
        free.add(name)
    for name in sorted(ids - mapped - free):
        errors.append("%s: widget id %s has no capability (setcap*.fi) and is not in %s" % (IDS, name, FREE))
    for name in sorted(mapped - ids):
        errors.append("setcap*.fi maps %s which is not a widget id" % name)
    return len(ids), len(mapped), len(free)


def parse_expect(root):
    rows = []
    for raw in read(root, EXPECT).splitlines():
        w = raw.split("#")[0].split()
        if len(w) == 3:
            rows.append((int(w[0]), w[1], int(w[2])))
    return rows


def trace_lines(logdir, page):
    path = os.path.join(logdir, "page-%d.log" % page)
    if not os.path.isfile(path):
        return None
    with open(path, encoding="utf-8", errors="replace") as fh:
        return TRACE_RE.findall(fh.read())


def check_logs(root, bare, full, errors):
    """bare = pages rendered with no hardware: the expected controls are greyed WITH a reason; full = fake=all: none is."""
    rows = parse_expect(root)
    for page, cap, minimum in rows:
        b = trace_lines(bare, page)
        f = trace_lines(full, page)
        if b is None or f is None:
            errors.append("page %d: no log" % page)
            continue
        hit = [t for t in b if t[1] == cap]
        if len(hit) < minimum:
            errors.append("page %d: %d control(s) greyed for '%s' without hardware, expected >= %d" % (page, len(hit), cap, minimum))
        for _id, _cap, why in hit:
            if not why.strip() or why.startswith("caps.why."):
                errors.append("page %d id %s: reason text missing for '%s'" % (page, _id, cap))
        left = [t for t in f if t[1] == cap]
        if left:
            errors.append("page %d: %d control(s) still greyed for '%s' with fake hardware" % (page, len(left), cap))
    return len(rows)


# Capabilities a laptop with a touchpad (and its pointer) always has: no control may be greyed for these on such a device.
PAD_CAPS = ("touchpad", "pointer")


def check_pad_only(root, padlog, errors):
    """padlog = pages rendered with only a touchpad + pointer (fake=touchpad,mouse): nothing greys for the pad capabilities."""
    pages = sorted({page for page, cap, _ in parse_expect(root) if cap in PAD_CAPS})
    for page in pages:
        lines = trace_lines(padlog, page)
        if lines is None:
            errors.append("page %d: no log in the touchpad-only render" % page)
            continue
        left = [t for t in lines if t[1] in PAD_CAPS]
        if left:
            errors.append("page %d: %d control(s) greyed (ids %s) although a touchpad is present" % (page, len(left), ",".join(t[0] for t in left)))
    return len(pages)


def main():
    root = sys.argv[1]
    errors = []
    caps = cap_names(root)
    if len(caps) < 15:
        errors.append("%s: capability names not found" % HWCAPS)
    nf = check_manifest(root, caps, errors)
    ni, nm, nfree = check_ids(root, errors)
    print("  manifest: %d operable fields checked; widget ids: %d (%d mapped, %d allowlisted)" % (nf, ni, nm, nfree))
    if len(sys.argv) >= 4:
        nr = check_logs(root, sys.argv[2], sys.argv[3], errors)
        print("  preview logs: %d expectations" % nr)
    if len(sys.argv) == 5:
        print("  touchpad-only pages: %d checked" % check_pad_only(root, sys.argv[4], errors))
    for e in errors:
        print("  FAIL  " + e)
    print("SETTINGSCAPS-CHECK: %d error(s)" % len(errors))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
