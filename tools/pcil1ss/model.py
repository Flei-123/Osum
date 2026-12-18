# SPDX-License-Identifier: GPL-2.0-only
"""Independent Python model of the L1 PM Substates plan (PCIe base spec 5.5.3, Linux aspm_calc_l12_info), written
from the register layout and not from lib/pcie/l1ss.fi: bit fields are cut with divmod, scales come from a table."""

PWRON_US = {0: 2, 1: 10, 2: 100}
THR_NS = {0: 1, 1: 32, 2: 1024, 3: 32768, 4: 1048576, 5: 33554432}
L12_BITS = 0b0101


def bits(v, lo, width):
    return (v // (1 << lo)) % (1 << width)


def pwron(cap):
    scale, value = bits(cap, 16, 2), bits(cap, 19, 5)
    return PWRON_US.get(scale, 0) * value


def slower_end(parent, child):
    return parent if pwron(parent) > pwron(child) else child


def common_mode(parent, child):
    return max(bits(parent, 8, 8), bits(child, 8, 8))


def enables(parent, child, ltr):
    en = bits(parent & child, 0, 4)
    reserved = bits(parent, 16, 2) == 3 or bits(child, 16, 2) == 3
    if not ltr or reserved:
        en &= ~L12_BITS & 0xF
    return en


def threshold_us(parent, child):
    return 2 + 4 + common_mode(parent, child) + pwron(pwron_cap(parent, child))


def pwron_cap(parent, child):
    return slower_end(parent, child)


def encode(us):
    ns = us * 1000
    for scale in range(6):
        if ns <= 0x3FF * THR_NS[scale]:
            return scale * 1024 + ns // THR_NS[scale]
    return 5 * 1024 + 0x3FF


def ctl2(parent, child):
    src = slower_end(parent, child)
    return bits(src, 16, 2) + 8 * bits(src, 19, 5)


def ctl1(parent, child, ltr, is_parent):
    en = enables(parent, child, ltr)
    if en & L12_BITS == 0:
        return en
    enc = encode(threshold_us(parent, child))
    v = en + (enc % 1024) * (1 << 16) + (enc // 1024) * (1 << 29)
    if is_parent:
        v += common_mode(parent, child) * 256
    return v


def mask(is_parent):
    return 0xF + 0x3FF * (1 << 16) + 7 * (1 << 29) + (0xFF00 if is_parent else 0)


def answer(parent, child, ltr):
    return "en=%d c1p=%d c1c=%d c2=%d m1p=%d m1c=%d thr_us=%d cm=%d on=%d " % (
        enables(parent, child, ltr), ctl1(parent, child, ltr, True), ctl1(parent, child, ltr, False),
        ctl2(parent, child), mask(True), mask(False), threshold_us(parent, child), common_mode(parent, child), pwron(parent))
