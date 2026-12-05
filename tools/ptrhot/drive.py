# SPDX-License-Identifier: GPL-2.0-only
import json
import os
import socket
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "vmsvga"))
from vnclib import Mon  # noqa: E402

mon_sock, qmp_sock, serial, plug = sys.argv[1:5]
LOGIN_WAIT_S = 200
READY_MARKER = os.environ.get("READY_MARKER", "glogin: ready")
ENUM_WAIT_S = 6
MOVE_STEPS = 40


def read_serial():
    try:
        return open(serial, errors="replace").read()
    except OSError:
        return ""


def wait_for(marker, timeout):
    end = time.time() + timeout
    while time.time() < end:
        if marker in read_serial():
            return True
        time.sleep(0.3)
    return False


class Qmp:
    def __init__(self, path):
        self.s = None
        for _ in range(300):
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                s.connect(path)
                self.s = s
                break
            except OSError:
                s.close()
                time.sleep(0.1)
        if self.s is None:
            raise SystemExit("qmp: cannot connect")
        self.buf = b""
        self.line()
        self.call("qmp_capabilities")

    def line(self):
        while b"\n" not in self.buf:
            data = self.s.recv(4096)
            if not data:
                raise SystemExit("qmp: closed")
            self.buf += data
        first, self.buf = self.buf.split(b"\n", 1)
        return json.loads(first)

    def call(self, cmd, args=None):
        msg = {"execute": cmd}
        if args is not None:
            msg["arguments"] = args
        self.s.sendall((json.dumps(msg) + "\n").encode())
        while True:
            reply = self.line()
            if "return" in reply or "error" in reply:
                return reply

    def move(self, dx, dy):
        return self.call("input-send-event", {"events": [
            {"type": "rel", "data": {"axis": "x", "value": dx}},
            {"type": "rel", "data": {"axis": "y", "value": dy}}]})


def main():
    mon = Mon(mon_sock)
    if not wait_for(READY_MARKER, LOGIN_WAIT_S):
        print("login-screen-missing")
        mon.quit()
        return
    q = Qmp(qmp_sock)
    if plug == "yes":
        print("plug", q.call("device_add", {"driver": "usb-mouse", "bus": "xhci.0", "id": "m1"}))
        time.sleep(ENUM_WAIT_S)
        for i in range(MOVE_STEPS):
            reply = q.move(6, 4)
            if i == 0:
                print("move", reply)
            time.sleep(0.05)
        time.sleep(2)
    else:
        time.sleep(ENUM_WAIT_S + 4)
    print("done")
    mon.quit()


main()
