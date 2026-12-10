#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import socket
import sys
import time

SETTLE_S = 0.3


def main():
    sock = socket.socket(socket.AF_UNIX)
    sock.connect(sys.argv[1])
    time.sleep(SETTLE_S)
    sock.send(("device_del %s\n" % sys.argv[2]).encode())
    time.sleep(SETTLE_S)


main()
