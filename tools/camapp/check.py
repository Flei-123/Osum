#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Verdicts of the camapp gate: python3 -I check.py <kind: live|none|shots> <serial.txt>.

The expected preview hash is computed here from the gadget's test frame (tools/usbredir/uvcmodel.py) with a second
implementation of the YUYV -> XRGB conversion (BT.601 limited range, lib/uvc/uvc.fi put_px) and FNV-1a 64 over B, G, R, 0xFF.
"""
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "usbredir"))
import uvcmodel

HASH_SEED = 0xCBF29CE484222325
HASH_PRIME = 0x100000001B3
PHOTO_PATH = r"/(?:data|users/[^/ ]+)/Pictures/Camera/Camera_\d{8}_\d{6}(?:_\d+)?\.png"
FMT_YUY2 = 1
FRAME_DEFAULT = 1
FRAME_SMALL = 2


def verdict(name, cond, note=""):
    print("CHECK %s %s %s" % (name, "ok" if cond else "fail", note))


def clamp8(v):
    return max(0, min(255, v))


def xrgb(y, u, v):
    c, d, e = y - 16, u - 128, v - 128
    bias = 131072
    r = ((298 * c + 409 * e + 128 + bias) >> 8) - 512
    g = ((298 * c - 100 * d - 208 * e + 128 + bias) >> 8) - 512
    b = ((298 * c + 516 * d + 128 + bias) >> 8) - 512
    return bytes((clamp8(b), clamp8(g), clamp8(r), 255))


def expected_hash(frame):
    src = uvcmodel.frame_pixels(FMT_YUY2, frame)
    out = bytearray()
    for i in range(0, len(src), 4):
        y0, u, y1, v = src[i:i + 4]
        out += xrgb(y0, u, v) + xrgb(y1, u, v)
    h = HASH_SEED
    for b in out:
        h = ((h ^ b) * HASH_PRIME) & 0xFFFFFFFFFFFFFFFF
    return h


def lines(serial):
    return [m.group(1).strip() for m in re.finditer(r"camera: ([^\r\n]*)", serial)]


def first(evs, pattern):
    for e in evs:
        m = re.match(pattern, e)
        if m:
            return m
    return None


def all_of(evs, pattern):
    return [m for m in (re.match(pattern, e) for e in evs) if m]


def check_common(serial, evs):
    verdict("ready", any(e == "ready" for e in evs))
    verdict("no_crash", not re.search(r"EXCEPTION|panic|user fault", serial))


def check_pixels(evs):
    frames = all_of(evs, r"frame w=(\d+) h=(\d+) hash=(\d+)")
    f = frames[0] if frames else None
    want = expected_hash(FRAME_DEFAULT)
    verdict("preview_pixels", bool(f) and (f.group(1), f.group(2)) == ("160", "120") and int(f.group(3)) == want,
            "got %s want 160x120 %d" % (f.groups() if f else None, want))
    return frames


def check_live(evs):
    verdict("state_live", first(evs, r"state live cams=1 err=\d+ w=160 h=120") is not None)
    check_pixels(evs)
    saved = first(evs, r"saved (%s) hash=(\d+)" % PHOTO_PATH)
    want = expected_hash(FRAME_DEFAULT)
    verdict("shutter_saved", bool(saved) and int(saved.group(2)) == want, "saved=%s" % (saved.groups() if saved else None,))
    back = first(evs, r"readback (ok|bad) hash=(\d+)")
    verdict("saved_file_matches", bool(back) and back.group(1) == "ok" and int(back.group(2)) == want,
            "readback=%s" % (back.groups() if back else None,))
    opened = first(evs, r"open (%s)" % PHOTO_PATH)
    verdict("thumbnail_opens_photo", bool(opened) and bool(saved) and opened.group(1) == saved.group(1))
    verdict("size_switch", first(evs, r"size 80 x 60 ok") is not None)
    frames = all_of(evs, r"frame w=80 h=60 hash=(\d+)")
    small = expected_hash(FRAME_SMALL)
    verdict("small_pixels", bool(frames) and int(frames[0].group(1)) == small, "want %d" % small)
    verdict("rects_reported", first(evs, r"rect name=shutter ") is not None and first(evs, r"rect name=thumb ") is not None)


def check_none(evs):
    states = all_of(evs, r"state none cams=0 err=\d+")
    verdict("empty_state_none", len(states) >= 1)
    verdict("retry_keeps_empty_state", len(states) >= 2, "state lines: %d" % len(states))
    verdict("no_frames_without_camera", first(evs, r"frame ") is None)
    verdict("retry_rect", first(evs, r"rect name=retry ") is not None)


def main():
    kind, path = sys.argv[1], sys.argv[2]
    with open(path, "rb") as f:
        serial = f.read().decode("latin1")
    evs = lines(serial)
    check_common(serial, evs)
    if kind == "live":
        check_live(evs)
    elif kind == "none":
        check_none(evs)
    else:
        check_pixels(evs)


main()
