#!/usr/bin/env python3
"""Input jobs reach jarvisd as `input <word>` + payload (type text, login name).

Usage: test_input_jobs.py [bridge_server.py]  -- a second path runs the wire part
against another server copy (counter-check with the old main version).
"""
import json, os, secrets, shutil, subprocess, sys, tempfile, time, urllib.request
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization

HERE = os.path.dirname(os.path.abspath(__file__))
SERVER = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "bridge_server.py")
PORT = 18093
W = tempfile.mkdtemp(prefix="bridge-input-")
URL = "http://127.0.0.1:%d" % PORT
ok = bad = 0


def chk(name, cond, extra=""):
    global ok, bad
    if cond:
        ok += 1
        print("OK   ", name)
    else:
        bad += 1
        print("FAIL ", name, extra)


def api(key, path, obj):
    h = {"Content-Type": "application/json", "X-Bridge-Admin": key}
    r = urllib.request.Request(URL + path, data=json.dumps(obj).encode(), headers=h, method="POST")
    return json.loads(urllib.request.urlopen(r, timeout=10).read() or b"{}")


class Device:
    def __init__(self):
        self.k = Ed25519PrivateKey.generate()
        raw = self.k.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
        self.pub = raw.hex()
        self.device_id = "osum-" + self.pub[:12]
        self.sid = secrets.token_hex(8)

    def send(self, header, payload=b""):
        body = (header + " " + str(len(payload))).encode() + b"\n" + payload
        r = urllib.request.Request(URL + "/bridge/wire", data=body, headers={"X-Bridge-Wire": self.sid})
        return urllib.request.urlopen(r, timeout=10).read()

    def login(self):
        self.send("osum-bridge 1")
        challenge = self.send("hello " + self.pub).decode().split()[1]
        return self.send("proof " + self.k.sign(bytes.fromhex(challenge)).hex()).decode().split()[0]

    def next_job(self):
        raw = self.send("poll")
        head, _, payload = raw.partition(b"\n")
        f = head.decode().split()
        return f, payload


def wire_job(key, dev, target, value):
    api(key, "/bridge/job", {"device": dev.device_id, "kind": "input", "target": target, "value": value})
    f, payload = dev.next_job()
    if len(f) < 5 or f[0] != "job":
        return None, None, payload
    arg = bytes.fromhex(f[3]).decode() if f[3] != "0" else ""
    dev.send("done %s ok" % f[1], b"ok")
    return f[2], arg, payload


def check_unit():
    sys.path.insert(0, HERE)
    import jobwire
    chk("unit: type -> word + text payload", jobwire.job_content("input", "type", "hi there") == ("type", b"hi there"))
    chk("unit: login -> word + name payload", jobwire.job_content("input", "login", "justin") == ("login", b"justin"))
    chk("unit: tap keeps target", jobwire.job_content("input", "tap 1 2 1 1", "") == ("tap 1 2 1 1", b""))
    chk("unit: value-only input stays a command", jobwire.job_content("input", "", "size") == ("size", b""))
    chk("unit: legacy mouse uses value", jobwire.job_content("mouse", "", "10 20") == ("10 20", b""))
    chk("unit: write b64 payload", jobwire.job_content("write", "/f", "b64:aGk=") == ("/f", b"hi"))
    chk("unit: run uses target", jobwire.job_content("run", "ls", "") == ("ls", b""))


def check_wire():
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    srv = subprocess.Popen([sys.executable, SERVER, "--port", str(PORT), "--bind", "127.0.0.1", "--root", W],
                           env=env, stderr=open(W + "/log.txt", "a"), stdout=subprocess.DEVNULL)
    try:
        time.sleep(1.2)
        key = open(W + "/admin.key").read().strip()
        dev = Device()
        api(key, "/bridge/pair", {"what": "preauth", "pubkey": dev.pub})
        chk("wire: device login", dev.login() == "welcome")
        kind, arg, payload = wire_job(key, dev, "type", "Hello 1")
        chk("wire: type job = input type + payload", (kind, arg, payload) == ("input", "type", b"Hello 1"), (kind, arg, payload))
        kind, arg, payload = wire_job(key, dev, "login", "justin")
        chk("wire: login job = input login + payload", (kind, arg, payload) == ("input", "login", b"justin"), (kind, arg, payload))
        kind, arg, payload = wire_job(key, dev, "tap 5 6 1 1", "")
        chk("wire: tap job unchanged", (kind, arg, payload) == ("input", "tap 5 6 1 1", b""), (kind, arg, payload))
    finally:
        srv.terminate()
        srv.wait(5)


if len(sys.argv) <= 1:
    check_unit()
check_wire()
print("\n%d OK / %d FAIL" % (ok, bad))
shutil.rmtree(W, ignore_errors=True)
sys.exit(1 if bad else 0)
