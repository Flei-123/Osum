#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Independent Python model of lib/thc (ithc-linux register layout, iptsd report formats).

Usage: oracle.py <oracle binary>. Prints "  OK" / "  FAIL" lines, exit status 1 on any failure."""
import os
import struct
import subprocess
import sys

TOUCH_TIP, TOUCH_PEN, TOUCH_IN_RANGE, TOUCH_BARREL, TOUCH_ERASER = 1, 4, 8, 16, 32
results = []


def check(cond, text):
    results.append(bool(cond))
    print(("  OK    " if cond else "  FAIL  ") + text)


def run(binary, lines):
    p = subprocess.run([binary], input="\n".join(lines) + "\n", capture_output=True, text=True, timeout=30)
    return p.stdout.splitlines()


def kv(line):
    return dict(t.split("=", 1) for t in line.split()[1:] if "=" in t)


def hexs(b):
    return b.hex() if b else "-"


# ---- model ----------------------------------------------------------------
def ltr_encode(ns):
    scale, v = 0, ns
    while v > 0x3FF:
        scale += 1
        v >>= 5
    return (5, 0x3FF) if scale > 5 else (scale, v)


def ltr_word(a, i):
    (as_, av), (is_, iv) = ltr_encode(a), ltr_encode(i)
    return 0b1101 | (is_ << 4) | (iv << 7) | (as_ << 17) | (av << 20)


def ltr_mode_word(cur, idle):
    base = cur & ~0b1111
    return base | 0b1100 if idle else base | 0b0111


def poll_model(polls, frame):
    nxt = 0 if frame else min(polls + 1, 250)
    idle = 1 if nxt >= 250 else 0
    return nxt, idle, 40 if idle else 8


def spi_word(cur, div, d8, rm, wm):
    mask = (3 << 2) | (7 << 4) | (3 << 18) | (7 << 20) | (1 << 23)
    return (cur & ~mask & 0xFFFFFFFFFFFFFFFF) | (rm << 2) | (div << 4) | (wm << 18) | (div << 20) | (d8 << 23)


def rx_tail(n):
    return (n % 16) | (0 if (n // 16) & 1 else 0x80)


def prd_rx(idx, pages, phys):
    out = b""
    for p in range(pages):
        size = 4096 | (0x1000000 if p == pages - 1 else 0)
        out += struct.pack("<QII", (phys + p * 4096) >> 10, size, 0)
    return out


def hid_item(kind, tag, value, size=1):
    prefix = (tag << 4) | (kind << 2) | {0: 0, 1: 1, 2: 2, 4: 3}[size]
    return bytes([prefix]) + value.to_bytes(size, "little")


def sl4_descriptor():
    """The descriptor bytes the module logged on the Surface Laptop 4 (tools/thc/sl4-descriptor.klog)."""
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sl4-descriptor.klog")
    data = bytearray()
    for line in open(path):
        if line.startswith("desc+"):
            fields = line.split()
            assert int(fields[0][5:]) == len(data), "descriptor dump has a gap"
            for word in fields[1:]:
                data += struct.pack("<Q", int(word, 16))
    return bytes(data)


def scan_model(desc):
    """Independent HID item walker (no report table limit): returns (touch ids, mode id, meta id) the way iptsd
    picks them: touch data = input with scan time and gesture data usages, mode = one-byte vendor 0xFF00/0xC8
    feature, metadata = digitizer usage 0x63 feature."""
    page = rid = rsize = rcount = 0
    usages, ins, feats = [], {}, {}
    at = 0
    while at < len(desc):
        item_size = (0, 1, 2, 4)[desc[at] & 3]
        if at + 1 + item_size > len(desc):
            break
        kind, tag = (desc[at] >> 2) & 3, desc[at] >> 4
        value = int.from_bytes(desc[at + 1:at + 1 + item_size], "little")
        if kind == 1:
            page, rsize, rid, rcount = {0: (value, rsize, rid, rcount), 7: (page, value, rid, rcount),
                                        8: (page, rsize, value, rcount), 9: (page, rsize, rid, value)}.get(tag, (page, rsize, rid, rcount))
        if kind == 2 and tag == 0:
            usages.append((page, value & 0xFFFF))
        if kind == 0:
            if tag == 8:
                ins.setdefault(rid, set()).update(usages)
            if tag == 11:
                bits, seen = feats.get(rid, (0, set()))
                feats[rid] = (bits + rsize * rcount, seen | set(usages))
            usages = []
        at += 1 + item_size
    touch = [r for r, u in ins.items() if (0x0D, 0x56) in u and (0x0D, 0x61) in u]
    mode = [r for r, (bits, u) in feats.items() if bits == 8 and (0xFF00, 0xC8) in u]
    meta = [r for r, (_, u) in feats.items() if (0x0D, 0x63) in u]
    return touch, (mode or [4096])[0], (meta or [4096])[0]


def ipts_descriptor():
    """Digitizer collection with scan time + gesture data (touch data, id 7), vendor set-mode feature (id 5), metadata (id 6)."""
    d = hid_item(1, 0, 0x0D) + hid_item(2, 0, 0x04) + hid_item(0, 0xA, 1)
    d += hid_item(1, 8, 7) + hid_item(1, 7, 16) + hid_item(1, 9, 1)
    d += hid_item(2, 0, 0x56) + hid_item(0, 8, 2)
    d += hid_item(2, 0, 0x61) + hid_item(1, 7, 8) + hid_item(1, 9, 8) + hid_item(0, 8, 2)
    d += hid_item(0, 0xC, 0, 0)
    d += hid_item(1, 0, 0xFF00, 2) + hid_item(1, 8, 5) + hid_item(1, 7, 8) + hid_item(1, 9, 1)
    d += hid_item(2, 0, 0xC8) + hid_item(0, 0xB, 2)
    d += hid_item(1, 0, 0x0D) + hid_item(1, 8, 6) + hid_item(1, 7, 8) + hid_item(1, 9, 4)
    d += hid_item(2, 0, 0x63) + hid_item(0, 0xB, 2)
    return d


def stylus_1_0(prox, contact, button, rubber, x, y, pressure):
    state = prox | (contact << 1) | (button << 2) | (rubber << 3)
    return b"\0" * 4 + bytes([state]) + struct.pack("<HHH", x, y, pressure) + b"\0"


def stylus_1_51(prox, contact, button, rubber, x, y, pressure):
    state = prox | (contact << 1) | (button << 2) | (rubber << 3)
    return struct.pack("<HHHHHHH", 1, state, x, y, pressure, 4500, 9000) + b"\0\0"


def sub_frame(kind, samples):
    body = bytes([len(samples)]) + b"\0\0\0" + struct.pack("<I", 0x1234) + b"".join(samples)
    return bytes([kind, 0]) + struct.pack("<H", len(body)) + body


def hid_frame(kind, payload):
    return struct.pack("<IBBB", 7 + len(payload), 0, kind, 0) + payload


def touch_report(subs, report_id=7):
    return bytes([report_id]) + struct.pack("<H", 0x0100) + hid_frame(0, hid_frame(0xFF, b"".join(subs)))


def model_events(samples, kind):
    """samples: list of (prox, contact, button, rubber, x, y, pressure_raw) -> [(x, y, flags)]"""
    mul = 64 if kind == 0x10 else 16
    out = []
    for prox, contact, button, rubber, x, y, raw in samples:
        p = min(raw * mul, 0xFFFF)
        flags = TOUCH_PEN
        if prox:
            flags |= TOUCH_IN_RANGE
            if contact or p > 0:
                flags |= TOUCH_TIP
            if button:
                flags |= TOUCH_BARREL
            if rubber:
                flags |= TOUCH_ERASER
            flags |= p << 16
        out.append((min(x, 9600), min(y, 7200), flags))
    return out


def ev_line(events):
    return "E n=%d" % len(events) + "".join(" %d,%d,%d" % e for e in events)


# ---- cases ----------------------------------------------------------------
def cases():
    cmds, expect = [], []

    def case(cmd, want, text):
        cmds.append(cmd)
        expect.append((want, text))

    for a, i in ((50000, 100000000), (1, 1), (1023, 1024), (2 ** 40, 2 ** 50), (0, 0)):
        case("L %d %d" % (a, i), "L word=%d" % ltr_word(a, i), "ltr word active=%d idle=%d" % (a, i))
    for cur in (0, 0b1101, 0xFFFFFFFF, 0x12345670):
        for idle in (0, 1):
            case("M %d %d" % (cur, idle), "M word=%d" % ltr_mode_word(cur, idle), "ltr mode word cur=%d idle=%d" % (cur, idle))
    # Idle backoff: 8 ms while frames flow, 40 ms after 250 silent polls (2 s), back to 8 ms on the first frame.
    for polls, frame in ((0, 0), (1, 0), (248, 0), (249, 0), (250, 0), (251, 0), (5000, 0), (0, 1), (249, 1), (250, 1), (5000, 1)):
        nxt, idle, ms = poll_model(polls, frame)
        case("Q %d %d" % (polls, frame), "Q next=%d idle=%d ms=%d" % (nxt, idle, ms), "poll policy silent=%d frame=%d -> idle=%d every %d ms" % (polls, frame, idle, ms))
    for cur, div, d8, rm, wm in ((0, 2, 1, 0, 0), (0xFFFFFFFF, 3, 0, 2, 0), (0x12345678, 7, 1, 1, 0)):
        ok = 1
        hz = 125000000 // (div * (8 if d8 else 1))
        case("S %d %d %d %d %d" % (cur, div, d8, rm, wm), "S ok=1 word=%d hz=%d" % (spi_word(cur, div, d8, rm, wm), hz),
             "spi config word div=%d div8=%d rm=%d" % (div, d8, rm))
    case("S 0 0 0 0 0", "S ok=0 word=%d hz=0" % spi_word(0, 0, 0, 0, 0), "spi clkdiv 0 rejected")
    case("S 0 8 0 0 0", "S ok=0 word=%d hz=%d" % (spi_word(0, 8, 0, 0, 0), 125000000 // 8), "spi clkdiv 8 rejected")
    case("S 0 2 0 3 0", "S ok=0 word=%d hz=%d" % (spi_word(0, 2, 0, 3, 0), 62500000), "spi read mode 3 rejected")
    for ven, dev, want in ((0x8086, 0xA0D0, 1), (0x8086, 0xA0D1, 1), (0x8086, 0x51D0, 1), (0x8086, 0x7E49, 1),
                           (0x8086, 0xA0D2, 0), (0x8086, 0x7AD0, 0), (0x1234, 0xA0D0, 0)):
        case("I %d %d" % (ven, dev), "I match=%d" % want, "pci id %04x:%04x match=%d" % (ven, dev, want))

    cfg = bytearray(64)
    struct.pack_into("<I", cfg, 0x08, 0x000A00FF)
    struct.pack_into("<I", cfg, 0x0C, 0x1C)
    struct.pack_into("<I", cfg, 0x14, 0x43495424)
    struct.pack_into("<I", cfg, 0x18, 0xFDA00A2E)
    struct.pack_into("<HH", cfg, 0x1C, 0x045E, 0x0C1A)
    case("C " + cfg.hex(), "C valid=1 rx=16384 tx=2624 vid=1118 pid=3098 div=7 div8=0 rmode=0", "device config of the documented SP7+ example (single read mode)")
    bad = bytearray(cfg)
    bad[0x14] ^= 0xFF
    quad = bytearray(cfg)
    struct.pack_into("<I", quad, 0x18, 0xFDA00A2E | 0xC0)
    case("C " + quad.hex(), "C valid=1 rx=16384 tx=2624 vid=1118 pid=3098 div=7 div8=0 rmode=2", "config advertising quad+dual reads quad")
    case("C " + bad.hex(), "C valid=0 rx=16384 tx=2624 vid=1118 pid=3098 div=7 div8=0 rmode=0", "config without $TIC marker invalid")
    dual = bytearray(cfg)
    struct.pack_into("<I", dual, 0x18, 0x00000050)
    case("C " + dual.hex(), "C valid=1 rx=16384 tx=2624 vid=1118 pid=3098 div=0 div8=1 rmode=1", "config dual-only / clkdiv8 bit")
    for cur, en, want in ((0x1C, 1, (0x1C & ~0x3F) | 4 | 1 | 24), (0x1C, 0, (0x1C & ~0x3F) | 4), (0xFFFFFFC0, 1, 0xFFFFFFC0 | 4 | 1 | 24)):
        case("T %d %d" % (cur, en), "T word=%d" % want, "touch_cfg enable=%d cur=%#x" % (en, cur))

    case("P 0 4 8192", "P ok=1 table=" + prd_rx(0, 4, 8192).hex(), "rx PRD table 4 pages buffer 0")
    case("P 3 2 65536", "P ok=1 table=" + prd_rx(3, 2, 65536).hex(), "rx PRD table buffer 3 of 2 pages")
    case("P 0 17 4096", "P ok=0 table=-", "rx PRD more than 16 pages refused")
    case("P 0 2 4097", "P ok=0 table=-", "rx PRD unaligned buffer refused")
    full = prd_rx(0, 3, 4096)
    case("Z 0 3 " + full.hex(), "Z size=12288", "rx size of a full 3-page buffer")
    short = bytearray(full)
    struct.pack_into("<I", short, 16 + 8, 0x1000000 | 1000)
    case("Z 0 3 " + bytes(short).hex(), "Z size=5096", "rx size ends at the END PRD")
    cut = bytearray(full)
    struct.pack_into("<I", cut, 8, 2000)
    case("Z 0 3 " + bytes(cut).hex(), "Z size=bad", "truncated PRD (not last, not a full page) rejected")
    noend = bytearray(full)
    struct.pack_into("<I", noend, 32 + 8, 4096)
    case("Z 0 3 " + bytes(noend).hex(), "Z size=bad", "table without END flag rejected")
    case("Y 12288 100", "Y ok=1 prd=" + struct.pack("<QII", 12288 >> 10, 100 | 0x1000000, 0).hex(), "tx PRD with END flag")
    case("Y 4096 5000", "Y ok=0 prd=-", "tx larger than one page refused")

    for n, head in ((0, 0), (0, 0x80), (1, 0), (15, 0x0F), (16, 0), (16, 0x10), (31, 0x9F), (32, 0), (5, 5), (5, 0x85)):
        tail = rx_tail(n)
        case("G %d %d" % (n, head), "G tail=%d empty=%d" % (tail, 1 if tail == (head ^ 0x80) else 0), "ring tail=%d head=%#x" % (n, head))

    def frame(code, data, extra=0):
        return struct.pack("<II", code, len(data) + extra) + b"\0" * 56 + data

    f = frame(3, b"\1\2\3\4\5")
    case("F %d %s" % (len(f), f.hex()), "F err=0 code=3 size=5", "rx frame well formed")
    case("F %d %s" % (len(f) - 1, f.hex()), "F err=2 code=3 size=5", "rx frame shorter than announced")
    case("F %d %s" % (len(f) + 1, f.hex()), "F err=2 code=3 size=5", "rx frame longer than announced")
    case("F 60 " + f.hex(), "F err=1 code=3 size=5", "rx frame shorter than the header")
    case("X 3 100 0102030405", "X len=16 data=" + struct.pack("<II", 3, 5).hex() + "0102030405000000", "tx set-feature padded to 4 bytes")
    case("X 7 100 0000000000000000", "X len=16 data=" + struct.pack("<II", 7, 8).hex() + "00" * 8, "tx get-descriptor request")
    case("X 3 12 0102030405", "X len=0 data=-", "tx larger than the buffer refused")
    case("X 3 13 0102030405", "X len=0 data=-", "tx still larger than cap by padding refused")
    case("X 3 16 0102030405", "X len=16 data=" + struct.pack("<II", 3, 5).hex() + "0102030405000000", "tx exactly fits")

    d = ipts_descriptor()
    case("D " + d.hex(), "D touch=7 mode=5 meta=6 ids=7 is8=0", "descriptor scan finds touch/mode/meta report ids")
    other = hid_item(1, 0, 0x0D) + hid_item(2, 0, 0x04) + hid_item(0, 0xA, 1) + hid_item(1, 8, 1) + hid_item(2, 0, 0x42) + hid_item(0, 8, 2)
    case("D " + other.hex(), "D touch=4096 mode=4096 meta=4096 ids= is8=0", "plain HID digitizer is not IPTS")
    scan_only = hid_item(1, 0, 0x0D) + hid_item(1, 8, 3) + hid_item(2, 0, 0x56) + hid_item(0, 8, 2)
    case("D " + scan_only.hex(), "D touch=4096 mode=4096 meta=4096 ids= is8=0", "scan time without gesture data is not touch data")
    wide = hid_item(1, 0, 0xFF00, 2) + hid_item(1, 8, 9) + hid_item(1, 7, 8) + hid_item(1, 9, 2) + hid_item(2, 0, 0xC8) + hid_item(0, 0xB, 2)
    case("D " + wide.hex(), "D touch=4096 mode=4096 meta=4096 ids= is8=0", "mode switch report must be one byte")
    case("D " + d[:-1].hex(), "D touch=7 mode=5 meta=4096 ids=7 is8=0", "truncated descriptor stops cleanly")

    real = sl4_descriptor()
    touch, mode, meta = scan_model(real)
    case("D " + real.hex(), "D touch=%d mode=%d meta=%d ids=%s is8=%d" % (touch[0], mode, meta, ",".join(map(str, touch)), 8 in touch),
         "Surface Laptop 4 descriptor (16 other report ids first): touch %s, mode %d, meta %d" % (touch, mode, meta))
    two = d + hid_item(1, 8, 8) + hid_item(2, 0, 0x56) + hid_item(0, 8, 2) + hid_item(2, 0, 0x61) + hid_item(0, 8, 2)
    case("D " + two.hex(), "D touch=7 mode=5 meta=6 ids=7,8 is8=1", "two touch data reports: both ids are accepted")

    s10 = [(1, 0, 0, 0, 100, 200, 0), (1, 1, 0, 0, 4800, 3600, 512), (1, 1, 1, 0, 9600, 7200, 1024), (0, 0, 0, 0, 10, 20, 0)]
    r = touch_report([sub_frame(0x10, [stylus_1_0(*s) for s in s10])])
    case("E 16 " + r.hex(), ev_line(model_events(s10, 0x10)), "stylus MPP 1.0: hover, touch, barrel, leave")
    s151 = [(1, 0, 0, 0, 5000, 3000, 0), (1, 1, 0, 0, 5001, 3001, 4096), (1, 0, 0, 1, 5002, 3002, 100), (1, 1, 1, 1, 9700, 7300, 4095)]
    r = touch_report([sub_frame(0x60, [stylus_1_51(*s) for s in s151])])
    case("E 16 " + r.hex(), ev_line(model_events(s151, 0x60)), "stylus MPP 1.51: eraser, button, pressure, clamped corner")
    both = touch_report([sub_frame(0x10, [stylus_1_0(*s10[1])]), sub_frame(0x60, [stylus_1_51(*s151[1])])])
    case("E 16 " + both.hex(), ev_line(model_events(s10[1:2], 0x10) + model_events(s151[1:2], 0x60)), "two stylus report frames in one HID frame")
    r = touch_report([sub_frame(0x10, [stylus_1_0(*s10[0]), stylus_1_0(*s10[1]), stylus_1_0(*s10[2])])])
    case("E 2 " + r.hex(), ev_line(model_events(s10[:2], 0x10)), "event buffer cap drops the extra samples")
    trunc = touch_report([sub_frame(0x10, [stylus_1_0(*s10[1]), stylus_1_0(*s10[2])])])
    case("E 16 " + trunc[:-5].hex(), "E n=0", "truncated report frame yields no events")
    flip = bytearray(touch_report([sub_frame(0x10, [stylus_1_0(*s10[1])])]))
    flip[3] = 0xFF
    case("E 16 " + bytes(flip).hex(), "E n=0", "HID frame size larger than the report rejected")
    inflated = bytearray(touch_report([sub_frame(0x10, [stylus_1_0(*s10[1])])]))
    inflated[19] = 0xFF
    case("E 16 " + bytes(inflated).hex(), "E n=0", "report frame size larger than its HID frame rejected")
    unknown = touch_report([bytes([0x25, 0]) + struct.pack("<H", 4) + b"\1\2\3\4"])
    case("E 16 " + unknown.hex(), "E n=0", "heatmap report frame is skipped")
    nested = bytes([7]) + struct.pack("<H", 1) + hid_frame(0, hid_frame(0, hid_frame(0, hid_frame(0, hid_frame(0, hid_frame(0xFF, sub_frame(0x10, [stylus_1_0(*s10[1])])))))))
    case("E 16 " + nested.hex(), "E n=0", "frame nesting deeper than the limit ignored")
    case("E 16 07", "E n=0", "report shorter than the headers")

    # register bank: bounded waits and read-modify-write
    case("B 0 4136 3 0 0", "B v32=3 v8=3", "bank: write32")
    case("B 2 4136 1 1 10", "B wait=1 v32=3 v8=3", "bank: wait32 sees the bit")
    case("B 2 4136 4 4 10", "B wait=0 v32=3 v8=3", "bank: wait32 times out when the bit never appears")
    case("B 2 4136 4 0 0", "B wait=0 v32=3 v8=3", "bank: zero spins never succeed")
    case("B 1 4136 10 255 0", "B v32=11 v8=11", "bank: bits32 keeps unmasked bits")
    case("B 3 4352 1311768467294899695 0 0", "B v32=2427178479 v8=239", "bank: 64-bit address, low dword")
    case("B 1 4356 0 0 0", "B v32=305419896 v8=120", "bank: 64-bit address, high dword")
    case("B 0 4356 0 0 0", "B v32=0 v8=0", "bank: clear high dword")
    case("B 3 4352 4294967296 0 0", "B v32=0 v8=0", "bank: 64-bit value above 4 GiB")
    case("B 0 4356 0 0 0", "B v32=0 v8=0", "bank: clear high dword again")
    case("B 4 4361 255 15 0", "B v32=15 v8=15", "bank: bits8")
    case("B 5 4361 15 15 5", "B wait8=1 v32=15 v8=15", "bank: wait8 sees the bits")
    # sequences on a bank that never reacts: the first stage that needs the device must fail, bounded
    CTRL_QUIET, CTRL_READY, CTRL_QUIESCE = 1 << 2, 1 << 29, 1 << 1
    spi_boot = (2 << 4) | (2 << 20) | (1 << 23)
    case("U 0 0", "U rc=1 ltr=0 spi=0 ctrl=2", "bring-up on a dead controller stops at quiesce")
    case("U 0 %d" % CTRL_READY, "U rc=1 ltr=0 spi=0 ctrl=%d" % (CTRL_READY | CTRL_QUIESCE), "bring-up without IS_QUIESCED stops at quiesce")
    case("U 0 %d" % (CTRL_QUIET | CTRL_READY),
         "U rc=3 ltr=%d spi=%d ctrl=%d" % (ltr_word(50000, 100000000), spi_boot, CTRL_QUIET | CTRL_READY),
         "bring-up: LTR and boot SPI speed written, stops when the quiesce bit never clears")
    case("U 0 %d" % CTRL_QUIET, "U rc=2 ltr=0 spi=0 ctrl=%d" % (CTRL_QUIET | CTRL_QUIESCE), "bring-up stops when the controller never reports READY")
    # The data ring is channel 1 (block at 0x1200); the channel 0 block (0x1100) must stay untouched (idle=0).
    case("U 1 0", "U rc=0 lo=%d hi=%d nb=15 np=3 tail=128 c2=128 idle=0 ltr=0 spi=0 ctrl=0" % (0x23456000, 1), "rx ring init on channel 1: address low/high, 16 buffers, 4 pages, empty ring")
    case("U 1 3", "U rc=8 lo=%d hi=%d nb=15 np=3 tail=0 c2=128 idle=0 ltr=0 spi=0 ctrl=0" % (0x23456000, 1), "rx ring init refuses a ring whose head is not zero")
    case("U 2 0", "U rc=9 ctl=41 idle=0 ltr=0 spi=0 ctrl=0", "rx enable times out when the THC never reports ENABLED")
    case("U 2 %d" % (1 << 8), "U rc=0 ctl=41 idle=0 ltr=0 spi=0 ctrl=0", "rx enable on channel 1 sets enable + error/data interrupts")
    case("U 5 165", "U tail=165 idle=0 ltr=0 spi=0 ctrl=0", "tail write goes to the data ring, channel 0 stays untouched")
    case("U 6 3", "U head=3 ltr=0 spi=0 ctrl=0", "head is read from the data ring, not from channel 0")
    case("U 6 131", "U head=131 ltr=0 spi=0 ctrl=0", "head keeps the lap parity bit")
    case("U 7 256", "U flags=0 st=256 idle=56 ltr=0 spi=0 ctrl=0", "rx ack: ENABLED alone is no flag, nothing is written")
    case("U 7 40", "U flags=40 st=40 idle=56 ltr=0 spi=0 ctrl=0", "rx ack returns the error and data flags and leaves channel 0 alone")
    case("U 7 296", "U flags=40 st=40 idle=56 ltr=0 spi=0 ctrl=0", "rx ack writes back only the flag bits it saw")
    case("U 8 4096", "U errors=4096 flags=4096 ltr=0 spi=0 ctrl=0", "controller error flags are returned")
    case("U 8 0", "U errors=0 flags=0 ltr=0 spi=0 ctrl=0", "no error flags: nothing returned")
    case("U 3 0", "U rc=10 ltr=0 spi=0 ctrl=0", "tx send times out when the THC keeps the SEND bit")
    case("U 4 0", "U rc=0 sz=0 ltr=0 spi=0 ctrl=0", "SPI command larger than the data window refused")
    return cmds, expect


def main():
    binary = sys.argv[1]
    cmds, expect = cases()
    out = run(binary, cmds)
    check(len(out) == len(expect), "oracle answered every command (%d of %d)" % (len(out), len(expect)))
    for got, (want, text) in zip(out, expect):
        check(got == want, text + ("" if got == want else "\n        want: %s\n        got:  %s" % (want, got)))
    sys.exit(0 if all(results) else 1)


if __name__ == "__main__":
    main()
