#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""sendkeys.py <mon.sock> (key <qemu-key> | type <text> | wait <seconds>)... -- type into a QEMU guest."""
import socket
import sys
import time

NAMES = {' ': 'spc', '.': 'dot', '-': 'minus', '/': 'slash', '_': 'shift-minus'}
KEY_GAP_S = 0.12


def key_name(char):
    if char in NAMES:
        return NAMES[char]
    return 'shift-' + char.lower() if char.isupper() else char


def main(argv):
    monitor = socket.socket(socket.AF_UNIX)
    monitor.connect(argv[0])
    monitor.recv(4096)

    def press(key):
        monitor.send(('sendkey %s\n' % key).encode())
        time.sleep(KEY_GAP_S)
        monitor.recv(65536)

    steps = argv[1:]
    while steps:
        op, arg, steps = steps[0], steps[1], steps[2:]
        if op == 'wait':
            time.sleep(float(arg))
        elif op == 'key':
            press(arg)
        else:
            for char in arg:
                press(key_name(char))


if __name__ == '__main__':
    main(sys.argv[1:])
