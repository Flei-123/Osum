#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Reads the pairing book of a test bridge server.

    book.py <root> list    one line per device: id, hostname, mac, enroll uid, hardware id
    book.py <root> json    the devices as Jarvis lists them (for plan.mjs)
"""
import json
import os
import sys

BOOK_NAME = 'pairing_book.json'


def load(root):
    try:
        with open(os.path.join(root, BOOK_NAME)) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def rows(book):
    out = []
    for device_id, d in sorted(book.items()):
        info = d.get('info') or {}
        out.append({'device_id': device_id, 'hostname': info.get('hostname', ''),
                    'mac': d.get('mac') or '', 'enroll_uid': d.get('enroll_uid') or '',
                    'hw_id': info.get('hw_id', '')})
    return out


def main(argv):
    if len(argv) != 3 or argv[2] not in ('list', 'json'):
        print(__doc__, file=sys.stderr)
        return 2
    items = rows(load(argv[1]))
    if argv[2] == 'json':
        print(json.dumps([{'device_id': r['device_id'], 'enroll_uid': r['enroll_uid'], 'mac': r['mac'],
                           'connected': False, 'info': {'hostname': r['hostname'], 'hw_id': r['hw_id']}} for r in items]))
        return 0
    for r in items:
        print('\t'.join([r['device_id'], r['hostname'] or '-', r['mac'] or '-', r['enroll_uid'] or '-', r['hw_id'] or '-']))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
