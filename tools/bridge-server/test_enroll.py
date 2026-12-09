#!/usr/bin/env python3
import json, os, secrets, shutil, subprocess, sys, tempfile, time, urllib.request, urllib.error
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import enroll

PORT = 18094
UID = "u_test_owner"
W = tempfile.mkdtemp(prefix="bridge-enroll-test-")
ok = bad = 0


def chk(name, cond, extra=""):
    global ok, bad
    if cond:
        ok += 1
        print("OK   ", name)
    else:
        bad += 1
        print("FAIL ", name, extra)


TOKEN = enroll.create(W, UID, "test image")
OTHER = enroll.create(W, "u_other", "revoked one")
enroll.revoke(W, enroll.token_hash(OTHER)[:16])
srv = subprocess.Popen([sys.executable, os.path.join(HERE, "bridge_server.py"), "--port", str(PORT), "--bind", "127.0.0.1", "--root", W],
                       stderr=open(W + "/log.txt", "a"), stdout=subprocess.DEVNULL)
time.sleep(1.2)
KEY = open(W + "/admin.key").read().strip()
URL = "http://127.0.0.1:%d" % PORT


def api(path, obj=None):
    data = json.dumps(obj).encode() if obj is not None else None
    r = urllib.request.Request(URL + path, data=data, headers={"Content-Type": "application/json", "X-Bridge-Admin": KEY},
                               method="POST" if data is not None else "GET")
    try:
        return json.loads(urllib.request.urlopen(r, timeout=10).read() or b"{}")
    except urllib.error.HTTPError as e:
        return {"http": e.code}


class Dev:
    def __init__(self):
        self.k = Ed25519PrivateKey.generate()
        self.pub = self.k.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw).hex()
        self.device_id = "osum-" + self.pub[:12]
        self.sid = secrets.token_hex(8)

    def send(self, header, payload=b""):
        r = urllib.request.Request(URL + "/bridge/wire", data=(header + " %d\n" % len(payload)).encode() + payload, headers={"X-Bridge-Wire": self.sid})
        return urllib.request.urlopen(r, timeout=10).read().decode()

    def hello(self, token=""):
        self.sid = secrets.token_hex(8)
        self.send("osum-bridge 1")
        return self.send(("hello %s %s" % (self.pub, token)).strip()).split()

    def login(self, token=""):
        a = self.hello(token)
        if not a or a[0] != "challenge":
            return a[0] if a else ""
        return self.send("proof " + self.k.sign(bytes.fromhex(a[1])).hex()).split()[0]


def entry(dev):
    for d in api("/bridge/devices").get("devices", []):
        if d.get("device_id") == dev.device_id:
            return d
    return {}


try:
    a, b = Dev(), Dev()
    chk("valid token: new device logs in at once", a.login(TOKEN) == "welcome")
    chk("valid token: second device logs in too", b.login(TOKEN) == "welcome")
    chk("two devices, two ids", a.device_id != b.device_id)
    chk("enrolled device carries the token owner", entry(a).get("enroll_uid") == UID, entry(a))
    chk("relogin without token works (key is paired)", a.login() == "welcome")
    a.send("info", b"hw=1A2B3C4D;hostname=LIVE-X-1a2b")
    chk("info line: machine id is stored (lower-case hex)", entry(a).get("info", {}).get("hw_id") == "1a2b3c4d", entry(a))
    a.send("info", b"hw=zz;hostname=LIVE-X-1a2b")
    chk("info line: malformed machine id is ignored", entry(a).get("info", {}).get("hw_id") == "1a2b3c4d")
    gone = Dev()
    gone.login(TOKEN)
    api("/bridge/forget", {"device": gone.device_id})
    chk("forget drops the enrollment owner (no re-adoption by Jarvis)", entry(gone).get("enroll_uid") == "", entry(gone))
    c = Dev()
    chk("no token: code pairing as before", c.hello()[0] == "pairing-needed")
    chk("no token: no owner", entry(c).get("enroll_uid") == "")
    chk("wrong token: code pairing", Dev().hello(secrets.token_hex(32))[0] == "pairing-needed")
    chk("revoked token: code pairing", Dev().hello(OTHER)[0] == "pairing-needed")
    blocked = Dev()
    blocked.hello()
    api("/bridge/pair", {"device": blocked.device_id, "what": "block"})
    chk("blocked device stays blocked with a valid token", blocked.hello(TOKEN)[0] != "challenge")
    srv.terminate()
    srv.wait(5)
    srv = subprocess.Popen([sys.executable, os.path.join(HERE, "bridge_server.py"), "--port", str(PORT), "--bind", "127.0.0.1", "--root", W],
                           stderr=open(W + "/log.txt", "a"), stdout=subprocess.DEVNULL)
    time.sleep(1.2)
    chk("owner survives a restart", entry(b).get("enroll_uid") == UID)
    chk("machine id survives a restart", entry(a).get("info", {}).get("hw_id") == "1a2b3c4d")
    log = open(W + "/log.txt").read()
    chk("token never in the log", TOKEN not in log and OTHER not in log)
finally:
    srv.terminate()
    srv.wait(5)
    shutil.rmtree(W, ignore_errors=True)

print("enroll: %d ok, %d failed" % (ok, bad))
sys.exit(1 if bad else 0)
