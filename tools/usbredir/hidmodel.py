# SPDX-License-Identifier: GPL-2.0-only
import struct
import time

MOUSE_STEP_MAX = 127
NIBBLE_WHEEL_MAX = 7
START_DELAY_SECS = 1.5
REPORT_GAP_SECS = 0.15

BUTTONS_3 = bytes.fromhex('0509190129031500250195037501810295017505810 1'.replace(' ', ''))
APP_MOUSE = bytes.fromhex('05010902a101')
PHYSICAL = bytes.fromhex('0901a100')
END2 = bytes.fromhex('c0c0')
XY_REL8 = bytes.fromhex('05010930093115812 57f7508950281 06'.replace(' ', ''))
XYW_REL8 = bytes.fromhex('0501093009310938158125 7f75089503 8106'.replace(' ', ''))
XY_REL16 = bytes.fromhex('05010930093116018026ff7f7510950281 06'.replace(' ', ''))
XY_REL12 = bytes.fromhex('0501093009 3116 01f826ff07750c950281 06'.replace(' ', ''))
WHEEL8 = bytes.fromhex('093815 8125 7f7508950181 06'.replace(' ', ''))
KEYBOARD = bytes.fromhex('05010906a10185020507 19e029e7150025017501950881029501750881 01 95067508150025650507190029658100c0'.replace(' ', ''))
CONSUMER = bytes.fromhex('050c0901a10185031500 26ff03 1900 2aff03 7510 9501 8100 c0'.replace(' ', ''))
VENDOR = bytes.fromhex('0600ff0901a10185041500 26ff00 7508 9503 0901 8102 c0'.replace(' ', ''))


def with_id(rid):
    return bytes([0x85, rid])


def desc_rid16():
    return APP_MOUSE + with_id(1) + PHYSICAL + BUTTONS_3 + XY_REL16 + WHEEL8 + END2


def desc_12bit():
    return APP_MOUSE + PHYSICAL + BUTTONS_3 + XY_REL12 + WHEEL8 + END2


def desc_nowheel():
    return APP_MOUSE + PHYSICAL + BUTTONS_3 + XY_REL8 + END2


def desc_boot():
    return APP_MOUSE + PHYSICAL + BUTTONS_3 + XYW_REL8 + END2


def desc_composite():
    mouse = APP_MOUSE + with_id(1) + PHYSICAL + BUTTONS_3 + XYW_REL8 + END2
    return mouse + KEYBOARD + CONSUMER + VENDOR


def pack_rid16(btn, dx, dy, wheel):
    return bytes([1, btn]) + struct.pack('<hhb', dx, dy, wheel)


def pack_12bit(btn, dx, dy, wheel):
    x = dx & 0xFFF
    y = dy & 0xFFF
    return bytes([btn, x & 0xFF, ((x >> 8) & 0xF) | ((y & 0xF) << 4), (y >> 4) & 0xFF, wheel & 0xFF])


def pack_nowheel(btn, dx, dy, wheel):
    return struct.pack('<Bbb', btn, dx, dy)


def pack_boot(btn, dx, dy, wheel):
    return struct.pack('<Bbbb', btn, dx, dy, wheel)


def pack_composite(btn, dx, dy, wheel):
    return bytes([1]) + pack_boot(btn, dx, dy, wheel)


def clamp_step(v):
    return max(-MOUSE_STEP_MAX, min(MOUSE_STEP_MAX, v))


def wheel_nibble(wheel):
    if wheel == 0:
        return 0
    n = min(abs(wheel), NIBBLE_WHEEL_MAX)
    return n if wheel < 0 else 16 - n


def expected_packets(btn, dx, dy, wheel, has_wheel):
    r = wheel_nibble(wheel) if has_wheel else 0
    out = []
    rx, ry = dx, dy
    while True:
        cx, cy = clamp_step(rx), clamp_step(ry)
        out.append((btn, cx & 0xFF, (-cy) & 0xFF, r))
        rx -= cx
        ry -= cy
        r = 0
        if rx == 0 and ry == 0:
            return out


MOUSE_STEPS = [
    (0, 5, 0, 0), (0, 0, 7, 0), (0, -3, -4, 0), (1, 0, 0, 0), (0, 0, 0, 1),
    (0, 0, 0, -1), (2, 10, -10, 2), (4, -20, 30, -3), (0, 0, 0, 0),
]
BIG_STEPS = [(0, 300, -200, 0), (0, -150, 90, 5)]
SPEC = {
    'rid16': (desc_rid16, pack_rid16, True, MOUSE_STEPS + BIG_STEPS),
    '12bit': (desc_12bit, pack_12bit, True, MOUSE_STEPS + BIG_STEPS),
    'nowheel': (desc_nowheel, pack_nowheel, False, MOUSE_STEPS),
    'boot': (desc_boot, pack_boot, True, MOUSE_STEPS),
    'composite': (desc_composite, pack_composite, True, MOUSE_STEPS),
}
COMPOSITE_EXTRA = [
    bytes([2, 0x02, 0, 0x04, 0, 0, 0, 0, 0]),
    bytes([2, 0, 0, 0, 0, 0, 0, 0, 0]),
    bytes([3, 0xE9, 0x00]),
    bytes([3, 0x00, 0x00]),
    bytes([4, 1, 2, 3]),
]


def build_reports(name):
    desc_fn, pack_fn, has_wheel, steps = SPEC[name]
    reports = []
    expect = []
    for i, (btn, dx, dy, wheel) in enumerate(steps):
        reports.append(pack_fn(btn, dx, dy, wheel))
        expect += expected_packets(btn, dx, dy, wheel, has_wheel)
        if name == 'composite' and i < len(COMPOSITE_EXTRA):
            reports.append(COMPOSITE_EXTRA[i])
    return reports, expect


def hid_ifaces(name):
    desc = SPEC[name][0]()
    extra = bytes([9, 0x21, 0x11, 0x01, 0, 1, 0x22]) + struct.pack('<H', len(desc))
    return [dict(n=0, alt=0, cls=3, sub=1, proto=2, extra=extra, eps=[(0x81, 3, 16 if name == 'composite' else 8, 10)])]


class HidModel:
    def __init__(self, name, log):
        self.name = name
        self.log = log
        self.desc = SPEC[name][0]()
        self.reports, self.expect = build_reports(name)
        self.sent = 0
        self.t0 = None
        self.next_at = 0.0
        self.protocol = 0

    def control(self, rt, req, val, idx, data, ln):
        if rt == 0x81 and req == 6 and (val >> 8) == 0x22:
            self.log('report descriptor read len=%d' % len(self.desc))
            return self.desc[:ln]
        if rt == 0x21 and req == 0x0B:
            self.protocol = val
            self.log('set_protocol %d' % val)
            return b''
        if rt == 0x21 and req == 0x0A:
            return b''
        if rt == 0xA1 and req == 3:
            return bytes([self.protocol])
        return None

    def next_report(self, int_ready):
        if not int_ready or self.sent >= len(self.reports):
            return None
        now = time.time()
        if self.t0 is None:
            self.t0 = now
            self.next_at = now + START_DELAY_SECS
        if now < self.next_at:
            return None
        pkt = self.reports[self.sent]
        self.sent += 1
        self.next_at = now + REPORT_GAP_SECS
        if self.sent == len(self.reports):
            self.log('hid sent %d reports' % self.sent)
        return pkt
