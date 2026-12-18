# SPDX-License-Identifier: GPL-2.0-only
"""The GPU trial stages: which boot words each one sets, which /proc/intelgpu fields it reads and what must be true.

The field names are the contract with the kernel side (docs/INTEL-GPU.md sections 19.3, 19.6, 19.7, 20.2 to 20.5):
a renamed field is fixed here and nowhere else.
"""
from dataclasses import dataclass

HEX_PREFIX = "0x"
# 1 ms = 2995575 TSC cycles on the Surface (docs/INTEL-GPU.md 19.3); only used to print hang_cycles in milliseconds.
SURFACE_CYCLES_PER_MS = 2995575


@dataclass(frozen=True)
class Stage:
    name: str
    words: tuple
    prefixes: tuple
    expect: dict
    fatal: bool = False
    note: str = ""
    available: bool = True
    settle_seconds: int = 0


STAGES = {
    "base": Stage("base", (), ("blit_", "hang_test", "ppgtt_status", "ppgtt_bad", "flip_status", "fallback_reason", "back_alias"),
                  {"blit_status": 7, "blit_verified": 1, "hang_test": 0, "blit_hangs": 0, "blit_resets": 0, "ppgtt_bad": 0},
                  fatal=True, note="default boot: copy engine on without any word"),
    "hang": Stage("hang", ("intelgpublit",), ("blit_", "hang_", "ppgtt_status", "ppgtt_bad"),
                  {"blit_status": 7, "hang_test": 1, "blit_hangs": 1, "blit_resets": 1, "blit_errors": 1, "blit_strikes": 0},
                  fatal=True, note="deliberate hang: watchdog, engine reset, CPU fallback"),
    "coh": Stage("coh", ("intelgpucoh",), ("coh_",), {"coh_status": 1},
                 note="cache coherence probe; coh_write/coh_read are the measurement, not pass/fail"),
    "comp_uc": Stage("comp_uc", ("intelgpucomp",), ("comp_", "back_sync_cyc_avg"), {"comp_status": 7, "comp_variant": 1},
                     note="compositor on the copy engine, uncached view with flushes"),
    "comp_wb": Stage("comp_wb", ("intelgpucompwb",), ("comp_", "coh_status", "coh_write", "coh_read", "back_sync_cyc_avg"),
                     {"comp_status": 7, "coh_status": 1}, note="write-back view; the driver refuses it unless the probe passed (comp_variant 1 + comp_wb_refused 1)"),
    "cursor": Stage("cursor", ("intelgpuddb",), ("cursor_", "hw_cursor"), {"cursor_status": 5, "cursor_errors": 0},
                    note="LOOK AT THE PANEL: is the pointer visible and where it should be? Only the boss can see that"),
    "rcs": Stage("rcs", ("intelgpurcs",), ("rcs_", "rcx_", "blit_status", "ppgtt_status", "ppgtt_bad"),
                 {"rcs_status": 7, "rcs_magic": 1, "rcs_pipe_magic": 1, "rcs_mocs": 96, "rcs_3d_status": 7,
                  "rcs_hang_test": 1, "rcs_hangs": 1, "rcs_resets": 1, "rcs_strikes": 0, "rcs_errors": 0,
                  "blit_status": 7, "ppgtt_bad": 0},
                 fatal=True, note="render engine (INTEL-GPU.md 20.2-20.5): PIPE_CONTROL fence + post-sync, MOCS table, "
                 "deliberate hang + reset, 3D solid + blend rect with pixel readback; prints all rcs_* diagnostics"),
    "dc": Stage("dc", ("intelgpudc", "intelgpupsr"), ("dmc", "dc_state", "dc5_count", "dc6_count", "pw_off", "psr_"),
                {"dmc": 0},
                note="display DMC firmware + DC5/DC6 allowed, panel PSR capabilities read only (docs/INTEL-GPU.md 21). "
                "pkg_c6/c8 and pkg_mw are read from /proc/cpus and /proc/thermal in an idle window, not here"),
    "psr": Stage("psr", ("intelgpudc", "intelgpupsron"), ("dmc", "dc_state", "dc5_count", "dc6_count", "pw_off", "psr_", "flip_status"),
                 {"dmc": 0, "psr_engage": 0, "psr_on": 1, "flip_status": 7}, settle_seconds=90,
                 note="PSR1 on top of the DMC (docs/INTEL-GPU.md 22.5): the driver engages after 30 presents, so the fields are read "
                 "settle_seconds after boot. LOOK AT THE PANEL (pointer, typing, window drag must show at once); dc5/dc6 counts, pkg_c6+ and pkg_mw come from the idle window"),
    "vbl": Stage("vbl", ("intelgpuvbl",), ("vbl_", "flip_status", "fallback_reason"),
                 {"vbl_irq_status": 1, "flip_status": 7, "vbl_fallbacks": 0}, settle_seconds=90,
                 note="flip-done interrupt wait (docs/INTEL-GPU.md 23): after 90 s of use vbl_irqs must be > 0 and grow with flip_count, "
                 "vbl_fallbacks 0, vbl_late/vbl_foreign small. Drag a window for a few seconds first (idle desktops flip ~once a minute). "
                 "LOOK AT THE PANEL: no flicker, no frozen picture. A fallback is not a failure of the boot, read vbl_fallback_reason"),
}

DEFAULT_ORDER = ("base", "hang", "coh", "comp_uc", "comp_wb")

# Gen9 (the HP's KBL HD 620): the engine runs behind a trial word and there is no deliberate-hang test before Gen12.
# The kernel prints no blit_/hang_ fields while the engine is off, so the base stage only judges the display path (it
# stays true after a Gen9 engine default is switched on).
GEN9_STAGES = {
    "base": Stage("base", (), ("flip_status", "fallback_reason"), {"flip_status": 7}, fatal=True,
                  note="default boot: display path only; the compose time here is the CPU baseline"),
    "blit": Stage("blit", ("intelgpublit",), ("blit_", "hang_test", "ppgtt_status", "ppgtt_bad"),
                  {"blit_status": 7, "blit_verified": 1, "hang_test": 0, "blit_errors": 0, "blit_hangs": 0, "blit_resets": 0, "ppgtt_bad": 0},
                  fatal=True, note="copy engine self-test behind the word"),
    "coh": STAGES["coh"],
    "comp_uc": STAGES["comp_uc"],
    "comp_wb": STAGES["comp_wb"],
}
GEN9_ORDER = ("base", "blit", "coh", "comp_uc", "comp_wb")


def parse_fields(text):
    """key=value tokens of /proc/intelgpu text as ints (decimal or 0x hex); non-numeric values stay strings."""
    out = {}
    for line in text.splitlines():
        for token in line.split():
            if "=" not in token:
                continue
            key, value = token.split("=", 1)
            try:
                out[key] = int(value, 16) if value.lower().startswith(HEX_PREFIX) else int(value)
            except ValueError:
                out[key] = value
    return out


def judge(stage, fields):
    """[(ok, label, detail)] for every expected field; a missing field fails with 'absent'."""
    rows = []
    for key, want in stage.expect.items():
        got = fields.get(key)
        rows.append((got == want, key, "want %s got %s" % (want, "absent" if got is None else got)))
    return rows


def stage_ok(rows):
    return all(ok for ok, _, _ in rows)


def hang_ms(fields, key="hang_cycles"):
    cycles = fields.get(key)
    return None if not isinstance(cycles, int) else cycles / SURFACE_CYCLES_PER_MS


def comp_us_avg(delta):
    """Average compose time (us) over a measurement window; None without a frame."""
    frames = delta.get("comp_n", 0)
    return None if frames <= 0 else delta.get("comp_us", 0) / frames
