#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Source-order checks for the kernel Intel GPU driver (no Intel GPU in QEMU, so these guards
cannot be exercised by a boot). Each rule runs on the real tree and on a mutated copy of the
function body; the mutated copy must fail (counter-proof). Prints OK/FAIL lines, exit 1 on FAIL."""
import pathlib
import re
import sys

DRV = pathlib.Path(__file__).resolve().parents[2] / "kernel/drv/gpu/intel"
PTE_WRITERS = ("ggtt.map_linear(", "ggtt.map_linear_attr(", "dbuf.setup(")
INVALIDATE = "ggtt.invalidate("


def functions(text):
    parts = re.split(r"^(?=fn )", text, flags=re.M)
    return {re.match(r"fn (\w+)", p).group(1): p for p in parts if p.startswith("fn ")}


def body(file, name):
    return functions((DRV / file).read_text(encoding="latin-1"))[name]


def flushed_after_pte_writes(src):
    last_write = max(src.rfind(w) for w in PTE_WRITERS)
    return last_write < 0 or src.find(INVALIDATE, last_write) > last_write


def before(src, first, second):
    a, b = src.find(first), src.find(second)
    return a >= 0 and b >= 0 and a < b


def stripe_guarded(src):
    return before(src, "fb.stripe(ks)", "copy_front(ks")


def ddb_checked(src):
    return before(src, "ddb_assigned()", "mmframe.frame_run(") and before(src, "ggtt.invalidate(", "mmio.permit_cursor()")


def drop_lines(src, needle):
    return "\n".join(l for l in src.splitlines() if needle not in l)


RULES = [
    ("igflip.stage flushes the GGTT after dbuf.setup", "igflip.fi", "stage", flushed_after_pte_writes, INVALIDATE),
    ("igcursor.stage flushes the GGTT after the cursor PTEs", "igcursor.fi", "stage", flushed_after_pte_writes, INVALIDATE),
    ("igblit.stage flushes the GGTT after the pool PTEs", "igblit.fi", "stage", flushed_after_pte_writes, INVALIDATE),
    ("igprobe.remap flushes the GGTT after the remap", "igprobe.fi", "remap", flushed_after_pte_writes, INVALIDATE),
    ("igflip.stage refuses a striped front before copy_front", "igflip.fi", "stage", stripe_guarded, "fb.stripe(ks)"),
    ("igcursor.stage checks the cursor DDB before enabling", "igcursor.fi", "stage", ddb_checked, "ddb_assigned()"),
]


def main():
    fails = 0
    for name, file, fn, rule, needle in RULES:
        src = body(file, fn)
        for label, ok in ((name, rule(src)), ("counter-proof: " + name, not rule(drop_lines(src, needle)))):
            print(("OK   " if ok else "FAIL ") + label)
            fails += 0 if ok else 1
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
