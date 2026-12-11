#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Host check for kernel/user/uikit/uishape.fi (CSS cursor keyword -> OS pointer form, used by the Certus backend).
# Usage: python3 -I tools/cursor/cssmap_check.py   (prints OK/FAIL lines, exit 1 on any FAIL)
import re
import sys

SHAPE_FILE = "kernel/user/uikit/uishape.fi"
CURSOR_LIB = "lib/cursor.fi"
# CSS keywords in the wire order of Certus (lib/css/cascade.fi cursor_keyword, "auto" dropped).
CSS_ORDER = ("default pointer text none context-menu help progress wait cell crosshair vertical-text alias copy move "
             "no-drop not-allowed grab grabbing all-scroll col-resize row-resize n-resize e-resize s-resize w-resize "
             "ne-resize nw-resize se-resize sw-resize ew-resize ns-resize nesw-resize nwse-resize zoom-in zoom-out").split()
# Expected form per keyword, written by name so a wrong index in the table shows up.
EXPECT = {
    "default": "ARROW", "pointer": "HAND", "text": "TEXT", "wait": "WAIT", "progress": "WAIT",
    "not-allowed": "NO", "no-drop": "NO", "move": "MOVE", "all-scroll": "MOVE", "copy": "COPY",
    "ew-resize": "WIDTH", "col-resize": "WIDTH", "e-resize": "WIDTH", "w-resize": "WIDTH",
    "ns-resize": "HEIGHT", "row-resize": "HEIGHT", "n-resize": "HEIGHT", "s-resize": "HEIGHT",
    "nesw-resize": "DIAG_NESW", "ne-resize": "DIAG_NESW", "sw-resize": "DIAG_NESW",
    "nwse-resize": "DIAG_NWSE", "nw-resize": "DIAG_NWSE", "se-resize": "DIAG_NWSE",
}
# uishape name -> lib/cursor.fi name
LIB_NAME = {"ARROW": "F_ARROW", "TEXT": "F_TEXT", "HAND": "F_HAND", "WIDTH": "F_WIDTH", "HEIGHT": "F_HEIGHT",
            "DIAG_NWSE": "F_DIAG1", "DIAG_NESW": "F_DIAG2", "MOVE": "F_CROSS", "WAIT": "F_WAITING", "NO": "F_NO",
            "COPY": "F_COPY"}

fails = 0


def check(cond, text):
    global fails
    print(("  OK    " if cond else "  FAIL  ") + text)
    if not cond:
        fails += 1


def consts(path, prefix):
    out = {}
    for m in re.finditer(r"^const (%s\w*): u64 = (\d+)" % prefix, open(path).read(), re.M):
        out[m.group(1)] = int(m.group(2))
    return out


shape = consts(SHAPE_FILE, "FORM_")
lib = consts(CURSOR_LIB, "F_")
table = [int(v) for v in re.search(r"FORM_BY_CSS_KIND: \[u64; (\d+)\] = \[([^\]]*)\]", open(SHAPE_FILE).read()).group(2).split(",")]
count = int(consts(SHAPE_FILE, "CSS_KIND_COUNT")["CSS_KIND_COUNT"])
shape_count = int(re.search(r"^const SHAPE_COUNT: u64 = (\d+)", open(CURSOR_LIB).read(), re.M).group(1))

for name, lib_name in LIB_NAME.items():
    check(shape["FORM_" + name] == lib[lib_name], "FORM_%s = %d matches lib/cursor.fi %s" % (name, shape["FORM_" + name], lib_name))
check(len(table) == count == len(CSS_ORDER), "table has %d entries, CSS_KIND_COUNT %d, %d keywords" % (len(table), count, len(CSS_ORDER)))
check(all(f < shape_count for f in table), "every table entry is a form the kernel has (< %d)" % shape_count)
for kind, word in enumerate(CSS_ORDER):
    if word in EXPECT:
        check(table[kind] == shape["FORM_" + EXPECT[word]], "cursor:%s (kind %d) -> %s" % (word, kind, EXPECT[word]))
print("CSSMAP: %d failed" % fails)
sys.exit(1 if fails else 0)
