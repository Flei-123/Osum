# SPDX-License-Identifier: GPL-2.0-only
import struct


def h(text):
    return bytes.fromhex(text.replace(' ', ''))


BOOT_KEYBOARD = h(
    '05 01 09 06 A1 01 05 07 19 E0 29 E7 15 00 25 01 75 01 95 08 81 02 95 01 75 08 81 01'
    '95 05 75 01 05 08 19 01 29 05 91 02 95 01 75 03 91 01 95 06 75 08 15 00 26 FF 00'
    '05 07 19 00 2A FF 00 81 00 C0')

UNIFYING_MOUSE = h(
    '05 01 09 02 A1 01 85 02 09 01 A1 00 95 10 75 01 15 00 25 01 05 09 19 01 29 10 81 02'
    '05 01 16 01 F8 26 FF 07 75 0C 95 02 09 30 09 31 81 06'
    '15 81 25 7F 75 08 95 01 09 38 81 06'
    '95 01 05 0C 0A 38 02 81 06 C0 C0')

HIDPP_VENDOR = h(
    '06 00 FF 09 01 A1 01 85 10 75 08 95 06 15 00 26 FF 00 09 01 81 00 09 01 91 00'
    '85 11 95 13 09 02 81 00 09 02 91 00 C0')

MOUSE16_NO_ID = h(
    '05 01 09 02 A1 01 09 01 A1 00 05 09 19 01 29 05 15 00 25 01 95 05 75 01 81 02'
    '95 01 75 03 81 03 05 01 09 30 09 31 16 01 80 26 FF 7F 75 10 95 02 81 06'
    '09 38 15 81 25 7F 75 08 95 01 81 06 C0 C0')

HIRES_MOUSE = h(
    '05 01 09 02 A1 01 85 01 09 01 A1 00 05 09 19 01 29 05 15 00 25 01 95 05 75 01 81 02'
    '95 01 75 03 81 03 05 01 09 30 09 31 16 01 80 26 FF 7F 75 10 95 02 81 06'
    'A1 02 85 01 09 48 15 00 25 0F 35 01 45 0F 75 04 95 01 B1 02 35 00 45 00 75 04 95 01 B1 03'
    '09 38 16 01 80 26 FF 7F 75 10 95 01 81 06 C0 C0 C0')

NOBOOT_MOUSE = h(
    '05 01 09 02 A1 01 85 03 09 01 A1 00 05 09 19 01 29 05 15 00 25 01 95 05 75 01 81 02'
    '95 01 75 03 81 03 05 01 09 30 09 31 16 01 80 26 FF 7F 75 10 95 02 81 06'
    '09 38 15 81 25 7F 75 08 95 01 81 06 05 0C 0A 38 02 95 01 81 06 C0 C0')

GAMING_VENDOR = h(
    '06 00 FF 09 01 A1 01 85 07 15 00 26 FF 00 75 08 95 07 09 02 81 02 09 03 91 02 C0')

UNIFYING_CONFIG = [
    dict(n=0, alt=0, cls=3, sub=1, proto=1, rd=BOOT_KEYBOARD, eps=[(0x81, 3, 8, 8)]),
    dict(n=1, alt=0, cls=3, sub=1, proto=2, rd=UNIFYING_MOUSE, eps=[(0x82, 3, 8, 2)]),
    dict(n=2, alt=0, cls=3, sub=0, proto=0, rd=HIDPP_VENDOR, eps=[(0x83, 3, 20, 2)]),
]

GAMING_CONFIG = [
    dict(n=0, alt=0, cls=3, sub=1, proto=2, rd=MOUSE16_NO_ID, eps=[(0x81, 3, 8, 1)]),
    dict(n=1, alt=0, cls=3, sub=0, proto=0, rd=GAMING_VENDOR, eps=[(0x82, 3, 8, 1)]),
]


LIGHTSPEED_CONFIG = [
    dict(n=0, alt=0, cls=3, sub=0, proto=0, rd=HIDPP_VENDOR, eps=[(0x81, 3, 20, 2)]),
    dict(n=1, alt=0, cls=3, sub=0, proto=0, rd=UNIFYING_MOUSE, eps=[(0x82, 3, 8, 1)]),
]

NOBOOT_CONFIG = [
    dict(n=0, alt=0, cls=3, sub=0, proto=0, rd=NOBOOT_MOUSE, eps=[(0x81, 3, 8, 1)]),
]


def hid_extra(rd):
    return bytes([9, 0x21, 0x11, 0x01, 0, 1, 0x22]) + struct.pack('<H', len(rd))


def ifaces(config):
    return [dict(n=c['n'], alt=c['alt'], cls=c['cls'], sub=c['sub'], proto=c['proto'],
                 extra=hid_extra(c['rd']), eps=c['eps']) for c in config]


def pack_rid12(btn, dx, dy, wheel):
    x = dx & 0xFFF
    y = dy & 0xFFF
    return bytes([2, btn & 0xFF, btn >> 8, x & 0xFF, ((x >> 8) & 0xF) | ((y & 0xF) << 4),
                  (y >> 4) & 0xFF, wheel & 0xFF, 0])


def pack_mouse16(btn, dx, dy, wheel):
    return struct.pack('<Bhhb', btn, dx, dy, wheel)


def pack_hires(btn, dx, dy, wheel):
    return struct.pack('<BBhhh', 1, btn, dx, dy, wheel)


def pack_noboot(btn, dx, dy, wheel):
    return struct.pack('<BBhhbb', 3, btn, dx, dy, wheel, 0)


def pack_boot_keyboard(modifier, key):
    return bytes([modifier, 0, key, 0, 0, 0, 0, 0])
