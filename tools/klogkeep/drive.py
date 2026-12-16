# SPDX-License-Identifier: GPL-2.0-only
import os
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "vmsvga"))
from vnclib import Mon  # noqa: E402

mon_sock, serial, login, run_s = sys.argv[1:5]
hotkey = sys.argv[5] if len(sys.argv) > 5 else ""
LOGIN_WAIT_S = 200
SIGNIN_WAIT_S = 60
PASSWORD = "startkennwort"
HOTKEY_DELAY_S = 15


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


def main():
    mon = Mon(mon_sock)
    if not wait_for("glogin: ready", LOGIN_WAIT_S):
        print("login-screen-missing")
        mon.quit()
        return
    if login == "yes":
        time.sleep(6)
        for c in PASSWORD:
            mon.cmd("sendkey " + c, 0.12)
        mon.cmd("sendkey ret", 0.3)
        print("signed-in", wait_for("glogin: signed in as", SIGNIN_WAIT_S))
        if hotkey:
            time.sleep(HOTKEY_DELAY_S)
            mon.cmd("sendkey " + hotkey, 0.3)
    time.sleep(float(run_s))
    print("done")


main()
