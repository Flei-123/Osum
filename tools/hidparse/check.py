#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'usbredir'))
import hidmodel

MOUSE_LINE = re.compile(r'hidev: mouse 0x([0-9a-f]+) x=0x([0-9a-f]+) y=0x([0-9a-f]+) r=0x([0-9a-f]+)')
DESC_LINE = re.compile(r'^desc: (.*)$', re.M)
HEX_BYTE = re.compile(r'0x([0-9a-f]{2})')
HIDDESC_HEAD = re.compile(r'^hiddesc (\d+) slot=(\d+) vid=0x([0-9a-f]+) pid=0x([0-9a-f]+) kind=(\d+) len=(\d+) fields=(\d+) hasid=(\d) ok=(\d)', re.M)
UEVENT = re.compile(r'^uevent: (\d+) add class=input bus=usb ids=10c4:0005 path=([0-9a-f]{8}) arg=(\d+)', re.M)
WHEELS = re.compile(r'hid keys=(\d+) moves=(\d+) wheels=(\d+)')

results = []


def check(label, ok, detail=''):
    results.append(ok)
    print('  %s  %s%s' % ('OK  ' if ok else 'FAIL', label, '' if ok else ' (%s)' % detail))


def mouse_packets(text):
    return [tuple(int(g, 16) for g in m.groups()) for m in MOUSE_LINE.finditer(text)]


def descriptor_bytes(text):
    out = bytearray()
    for line in DESC_LINE.findall(text):
        out += bytes(int(b, 16) for b in HEX_BYTE.findall(line))
    return bytes(out)


def pick_section(text, want):
    heads = list(HIDDESC_HEAD.finditer(text))
    best = (None, b'')
    for i, m in enumerate(heads):
        end = heads[i + 1].start() if i + 1 < len(heads) else len(text)
        desc = descriptor_bytes(text[m.start():end])
        if best[0] is None or desc == want:
            best = (m, desc)
        if desc == want:
            break
    return best


def check_uevent(label, text, want_hub):
    events = UEVENT.findall(text)
    check('%s: input add uevent for 10c4:0005 (%d)' % (label, len(events)), len(events) >= 1)
    if not events:
        return
    route = int(events[0][1], 16) & 0xFFFFF
    port = int(events[0][1], 16) >> 20
    check('%s: uevent path %s' % (label, 'goes through a hub' if want_hub else 'is the root port'),
          (route != 0) == want_hub and port >= 1, 'port=%d route=0x%x' % (port, route))


def main_nousb(label, text):
    check('%s: no input uevent without the USB driver' % label, UEVENT.search(text) is None)
    check('%s: no hid device listed' % label, HIDDESC_HEAD.search(text) is None)


def main_boot_only(label, text):
    check('%s: boot-only mode binds no pointer without a boot interface' % label, not mouse_packets(text))
    check('%s: no input uevent' % label, UEVENT.search(text) is None)


def main(name, path, label):
    text = open(path, errors='replace').read()
    if label.endswith('_nurboot'):
        main_boot_only(label, text)
        return
    if label.endswith('_nousb'):
        main_nousb(label, text)
        return
    check_uevent(label, text, '_hub' in label)
    desc_fn, _, has_wheel, steps = hidmodel.SPEC[name]
    reports, expect = hidmodel.build_reports(name)
    got = mouse_packets(text)
    check('%s: every pointer packet matches (%d expected)' % (name, len(expect)), got == expect,
          'got %d, first diff %s' % (len(got), next(((i, g, e) for i, (g, e) in enumerate(zip(got, expect)) if g != e), None)))
    head, desc = pick_section(text, desc_fn())
    check('%s: /proc/hiddesc lists the device' % name, head is not None)
    if head:
        check('%s: descriptor bytes read back exactly' % name, desc == desc_fn(), 'len %d' % len(desc))
        check('%s: parsed ok, vid:pid 10c4:0005' % name, head.group(9) == '1' and int(head.group(3), 16) == 0x10C4 and int(head.group(4), 16) == 5)
        want_id = '1' if name in ('rid16', 'composite') or name in hidmodel.SINGLE_ID else '0'
        check('%s: report ID flag' % name, head.group(8) == want_id)
    wheel_steps = sum(1 for s in steps if s[3] != 0) if has_wheel else 0
    found = WHEELS.findall(text)
    diag = WHEELS.match('hid keys=%s moves=%s wheels=%s' % found[-1]) if found else None
    check('%s: wheel events only when the device has a wheel (%d)' % (name, wheel_steps), diag is not None and int(diag.group(3)) == wheel_steps,
          diag.group(0) if diag else 'no inputdiag line')
    if name in ('composite', 'unifying'):
        check(name + ': keyboard report becomes a key press', diag is not None and int(diag.group(1)) >= 1,
              diag.group(0) if diag else '')
    bad = re.search(r'panic|exception|#PF|#GP|#UD', text, re.I)
    check('%s: no panic' % name, bad is None)


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else sys.argv[1])
    failed = results.count(False)
    sys.exit(1 if failed else 0)
