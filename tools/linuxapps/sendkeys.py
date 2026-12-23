#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""sendkeys.py <mon.sock> (key <qemu-key> | type <text> | wait <seconds> | shot <file.ppm> | move <dx,dy> | click <n>)...

Drives a QEMU guest through its monitor socket. `--file <steps>` reads one "op argument" per line (# comments)."""
import socket
import sys
import time

NAMES = {' ': 'spc', '.': 'dot', '-': 'minus', '/': 'slash', '_': 'shift-minus', '=': 'equal', ',': 'comma',
         '+': 'shift-equal', '*': 'shift-8', '(': 'shift-9', ')': 'shift-0', ':': 'shift-semicolon', ';': 'semicolon'}
KEY_GAP_S = 0.12


def key_name(char):
    if char in NAMES:
        return NAMES[char]
    return 'shift-' + char.lower() if char.isupper() else char


def read_steps(path):
    steps = []
    with open(path, encoding='utf-8') as handle:
        for line in handle:
            if line.strip() and not line.startswith('#'):
                op, _, arg = line.rstrip('\n').partition(' ')
                steps += [op, arg]
    return steps


def main(argv):
    monitor = socket.socket(socket.AF_UNIX)
    monitor.connect(argv[0])
    monitor.recv(4096)

    def send(command):
        monitor.send((command + '\n').encode())
        time.sleep(KEY_GAP_S)
        monitor.recv(65536)

    def press(key):
        send('sendkey %s' % key)

    steps = argv[1:]
    if steps[:1] == ['--file']:
        steps = read_steps(steps[1])
    while steps:
        op, arg, steps = steps[0], steps[1], steps[2:]
        if op == 'wait':
            time.sleep(float(arg))
        elif op == 'key':
            press(arg)
        elif op == 'shot':
            send('screendump %s' % arg)
        elif op == 'move':
            send('mouse_move %s' % arg.replace(',', ' '))
        elif op == 'click':
            send('mouse_button %s' % arg)
            send('mouse_button 0')
        elif op != 'type':
            raise SystemExit('sendkeys: unknown step ' + op)
        else:
            for char in arg:
                press(key_name(char))


if __name__ == '__main__':
    main(sys.argv[1:])
