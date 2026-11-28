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


def main(name, path):
    text = open(path, errors='replace').read()
    desc_fn, _, has_wheel, steps = hidmodel.SPEC[name]
    reports, expect = hidmodel.build_reports(name)
    got = mouse_packets(text)
    check('%s: every pointer packet matches (%d expected)' % (name, len(expect)), got == expect,
          'got %d, first diff %s' % (len(got), next(((i, g, e) for i, (g, e) in enumerate(zip(got, expect)) if g != e), None)))
    head = HIDDESC_HEAD.search(text)
    check('%s: /proc/hiddesc lists the device' % name, head is not None)
    if head:
        check('%s: descriptor bytes read back exactly' % name, descriptor_bytes(text) == desc_fn(), 'len %d' % len(descriptor_bytes(text)))
        check('%s: parsed ok, vid:pid 10c4:0005' % name, head.group(9) == '1' and int(head.group(3), 16) == 0x10C4 and int(head.group(4), 16) == 5)
        want_id = '1' if name in ('rid16', 'composite') else '0'
        check('%s: report ID flag' % name, head.group(8) == want_id)
    wheel_steps = sum(1 for s in steps if s[3] != 0) if has_wheel else 0
    found = WHEELS.findall(text)
    diag = WHEELS.match('hid keys=%s moves=%s wheels=%s' % found[-1]) if found else None
    check('%s: wheel events only when the device has a wheel (%d)' % (name, wheel_steps), diag is not None and int(diag.group(3)) == wheel_steps,
          diag.group(0) if diag else 'no inputdiag line')
    if name == 'composite':
        check('composite: keyboard report becomes a key press', diag is not None and int(diag.group(1)) >= 1,
              diag.group(0) if diag else '')
    bad = re.search(r'panic|exception|#PF|#GP|#UD', text, re.I)
    check('%s: no panic' % name, bad is None)


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
    failed = results.count(False)
    sys.exit(1 if failed else 0)
