# SPDX-License-Identifier: GPL-2.0-only
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'input'))
sys.path.insert(0, os.path.join(HERE, '..', 'usbredir'))
import hidmodel
import refparser

X_USAGE = 0x30
Y_USAGE = 0x31
WHEEL_USAGE = 0x38
DESKTOP_PAGE = 1
BOOT_STEP_CAP = 127
PROFILES = ('rid12', 'mouse16', 'hires', 'unifying', 'gaming', 'rid16', '12bit', 'noboot', 'lightspeed')
results = []


def check(label, ok, detail=''):
    results.append(ok)
    print('  %s  %s%s' % ('OK  ' if ok else 'FAIL', label, '' if ok else ' (%s)' % detail))


def signed(value, bits):
    return value - (1 << bits) if value >> (bits - 1) else value


def read_bits(data, offset, size):
    value = int.from_bytes(data, 'little') >> offset
    return value & ((1 << size) - 1)


def decode(fields, has_id, report):
    rid = report[0] if has_id else 0
    body = report[1:] if has_id else report
    out = {'x': 0, 'y': 0, 'w': 0}
    for field in fields:
        if field['kind'] != 'IN' or field['rid'] != rid or field['const'] or field['usage'] is None:
            continue
        if field['page'] != DESKTOP_PAGE:
            continue
        name = {X_USAGE: 'x', Y_USAGE: 'y', WHEEL_USAGE: 'w'}.get(field['usage'])
        if name:
            out[name] = signed(read_bits(body, field['bitoff'], field['bits']), field['bits'])
    return out


def boot_decode(report):
    return {'x': signed(report[1], 8), 'y': signed(report[2], 8)}


def run(name):
    desc_fn, _, _, steps = hidmodel.SPEC[name]
    head, raw_fields = refparser.parse(desc_fn())
    fields = refparser.expand(raw_fields)
    reports, _ = hidmodel.build_reports(name)
    mouse = [r for r in reports if not isinstance(r, tuple)]
    wrong_boot = 0
    good = True
    for report, (_, dx, dy, wheel) in zip(mouse, steps):
        got = decode(fields, bool(head['hasid']), report)
        good = good and got['x'] == dx and got['y'] == dy and got['w'] == wheel
        boot = boot_decode(report)
        if boot['x'] != dx or boot['y'] != dy:
            wrong_boot += 1
    check('%s: report-descriptor decode gives every expected X/Y/wheel' % name, good)
    return wrong_boot, len(mouse)


def main():
    for name in PROFILES:
        wrong, moving = run(name)
        check('%s: boot-layout reading (old behaviour) corrupts X/Y in %d of %d reports' % (name, wrong, moving),
              wrong > 0)
    print('offline: %d ok, %d fail' % (results.count(True), results.count(False)))
    return 1 if False in results else 0


if __name__ == '__main__':
    sys.exit(main())
