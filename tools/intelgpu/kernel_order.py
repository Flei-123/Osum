#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Source-order checks for the kernel Intel GPU driver (no Intel GPU in QEMU, so these guards
cannot be exercised by a boot). Each rule runs on the real tree and on a mutated copy of the
function body; the mutated copy must fail (counter-proof). Prints OK/FAIL lines, exit 1 on FAIL."""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
DRV = ROOT / "kernel/drv/gpu/intel"
KGSTAGE = ROOT / "kernel/ui/kgui/kgstage.fi"
WMCOMPOSE = ROOT / "kernel/ui/wm/wmcompose.fi"
PTE_WRITERS = ("ggtt.map_linear(", "ggtt.map_linear_attr(", "dbuf.setup(")
INVALIDATE = "ggtt.invalidate("


def functions(text):
    parts = re.split(r"^(?=fn )", text, flags=re.M)
    return {re.match(r"fn (\w+)", p).group(1): p for p in parts if p.startswith("fn ")}


def body(file, name):
    path = file if isinstance(file, pathlib.Path) else DRV / file
    return functions(path.read_text(encoding="latin-1"))[name]


def flushed_after_pte_writes(src):
    last_write = max(src.rfind(w) for w in PTE_WRITERS)
    return last_write < 0 or src.find(INVALIDATE, last_write) > last_write


def before(src, first, second):
    a, b = src.find(first), src.find(second)
    return a >= 0 and b >= 0 and a < b


def stripe_guarded(src):
    return before(src, "fb.stripe(ks)", "copy_front(ks")


def ddb_checked(src):
    return before(src, "ddb_ready(ks)", "mmframe.frame_run(") and before(src, "ggtt.invalidate(", "mmio.permit_cursor()")


def plane_shrinks_first(src):
    return before(src, "put_plane_range(curddb.new_plane_raw())", "put_cursor_range(curddb.cursor_raw()")


def ddb_window_closed(src):
    return before(src, "mmio.permit_ddb()", "put_plane_range(") and before(src, "put_cursor_range(old_cur", "mmio.forbid_ddb()")


def cursor_restored_first(src):
    return before(src, "put_cursor_range(old_cur", "put_plane_range(old_plane)")


def back_forces_present(src):
    # r1350: attach succeeded but the WM never called fb.flip (vsync path off) -> back_presented stayed 0 on the HP
    return before(src, "igback.attach(state)", "wmpresent.set_vsync(state, true)") \
        and before(src, "wmpresent.set_vsync(state, true)", "wmpresent.pend_add(state, 0, 0, w, h)") \
        and "ramback.attach(state)" in src and "M_NOPRESENT)\n        && (igback.attach(" in src


def compose_presents_frame(src):
    # compose = compose_frame + present_frame; the present half must stay in every caller of compose
    return before(src, "compose_frame(state)", "present_frame(state, painted)")


def present_shows_pending(src):
    # r1350: vsync mode only queues damage (S_PEND); every wmcompose.compose caller (sign-in screen, shell loop) must
    # reach fb.flip through present_pending, not just the WMHOLD demo loop in kgstage
    return before(src, "S_VSYNC", "present_pending(state)")


def drop_lines(src, needle):
    return "\n".join(l for l in src.splitlines() if needle not in l)


RULES = [
    ("igflip.stage flushes the GGTT after dbuf.setup", "igflip.fi", "stage", flushed_after_pte_writes, INVALIDATE),
    ("igcursor.stage flushes the GGTT after the cursor PTEs", "igcursor.fi", "stage", flushed_after_pte_writes, INVALIDATE),
    ("igblit.stage flushes the GGTT after the pool PTEs", "igblit.fi", "stage", flushed_after_pte_writes, INVALIDATE),
    ("igprobe.remap flushes the GGTT after the remap", "igprobe.fi", "remap", flushed_after_pte_writes, INVALIDATE),
    ("igflip.stage refuses a striped front before copy_front", "igflip.fi", "stage", stripe_guarded, "fb.stripe(ks)"),
    ("kgstage.surface turns the vsync present path on after igback.attach", KGSTAGE, "surface", back_forces_present,
     "wmpresent.set_vsync(state, true)"),
    ("wmcompose.compose presents the composed frame", WMCOMPOSE, "compose", compose_presents_frame,
     "present_frame(state, painted)"),
    ("wmcompose.present_frame shows the queued vsync damage (fb.flip) for every caller", WMCOMPOSE, "present_frame",
     present_shows_pending, "present_pending(state)"),
    ("igcursor.stage checks the cursor DDB before enabling", "igcursor.fi", "stage", ddb_checked, "ddb_ready(ks)"),
    ("igcurddb.program shrinks plane 1 before it writes the cursor range", "igcurddb.fi", "program", plane_shrinks_first,
     "put_plane_range(curddb.new_plane_raw())"),
    ("igcurddb.program closes the DDB write window after the last write", "igcurddb.fi", "program", ddb_window_closed,
     "mmio.forbid_ddb()"),
    ("igcurddb.program puts the cursor range back before plane 1", "igcurddb.fi", "program", cursor_restored_first,
     "put_cursor_range(old_cur"),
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
