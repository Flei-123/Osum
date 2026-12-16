#!/usr/bin/env python3
"""Start guard: without Ed25519 the bridge refuses to start unless --allow-hmac is given."""
import os
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SERVER = os.path.join(HERE, "bridge_server.py")
PORT = 18093
# Blocking the package makes the server's import fail as on a host without it.
NO_CRYPTO = ("import sys, runpy; sys.modules['cryptography'] = None; sys.path.insert(0, %r); "
             "sys.argv = [%r] + sys.argv[1:]; runpy.run_path(%r, run_name='__main__')" % (HERE, SERVER, SERVER))
ok = bad = 0


def chk(name, cond, extra=""):
    global ok, bad
    if cond:
        ok += 1
        print("OK   ", name)
    else:
        bad += 1
        print("FAIL ", name, extra)


def run(root, *extra, crypto=True):
    cmd = [sys.executable] + ([SERVER] if crypto else ["-c", NO_CRYPTO])
    cmd += ["--port", str(PORT), "--bind", "127.0.0.1", "--root", root] + list(extra)
    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    try:
        proc.wait(timeout=2.5)
    except subprocess.TimeoutExpired:
        proc.terminate()
        proc.wait(timeout=5)
        return None, proc.stderr.read()
    return proc.returncode, proc.stderr.read()


with tempfile.TemporaryDirectory(prefix="bridge-hmac-") as root:
    rc, err = run(root, crypto=False)
    chk("no Ed25519, no flag: start refused", rc == 2 and "refusing to start" in err, repr((rc, err[-200:])))
    rc, err = run(root, "--allow-hmac", crypto=False)
    chk("no Ed25519, --allow-hmac: server runs", rc is None, repr((rc, err[-200:])))
    chk("no Ed25519, --allow-hmac: warning logged", "WARNING: Ed25519 unavailable" in err)
    rc, err = run(root)
    chk("counter-proof: with Ed25519 the server runs without the flag", rc is None and "Ed25519 yes" in err, repr((rc, err[-200:])))
print("HMAC_GUARD: %d passed, %d failed" % (ok, bad))
sys.exit(1 if bad else 0)
