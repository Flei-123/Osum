#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Runs the lib/eap peer (tools/eap/peer_oracle.fi) against hostapd's integrated
EAP server through a minimal RADIUS client (RFC 2865/3579, MS-MPPE keys RFC 2548).

usage: radius_relay.py <oracle binary> <cert dir>   (cert dir from tools/eap/run.sh)
Prints one OK/FAIL line per case, last line "relay: <ok> ok, <bad> bad"; exit 0 = all OK.
The MSK the peer derives is compared with the MS-MPPE-Recv/Send-Key hostapd hands
to the access point -- the value the 4-way handshake will use.
"""
import hashlib, hmac, os, socket, struct, subprocess, sys, tempfile, time

SECRET = b"gate-secret"
USER, PASSWORD = "alice", "Sch00l pass"
UTF8_USER, UTF8_PASSWORD = "bob", "Pässwört€x"
ANON = "anonymous@htl.test"
SERVER_NAME = "radius.htl.test"
ACCESS_REQUEST, ACCESS_ACCEPT, ACCESS_REJECT, ACCESS_CHALLENGE = 1, 2, 3, 11
ATTR_USER_NAME, ATTR_STATE, ATTR_VSA, ATTR_EAP, ATTR_MSG_AUTH = 1, 24, 26, 79, 80
VENDOR_MS, MS_MPPE_SEND, MS_MPPE_RECV = 311, 16, 17
FAIL_TLS, FAIL_PASSWORD, FAIL_REJECTED, FAIL_UNTRUSTED = 1, 2, 5, 6
V_NAME, V_UNKNOWN_ISSUER = 4, 5
MAX_ROUNDS = 60


def free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def start_hostapd(work, certs, port):
    with open(os.path.join(work, "users"), "w", encoding="utf-8") as f:
        f.write('* PEAP,TTLS\n')
        f.write(f'"{USER}" MSCHAPV2,TTLS-PAP "{PASSWORD}" [2]\n')
        f.write(f'"{UTF8_USER}" MSCHAPV2,TTLS-PAP "{UTF8_PASSWORD}" [2]\n')
    with open(os.path.join(work, "clients"), "w") as f:
        f.write(f"127.0.0.1/32 {SECRET.decode()}\n")
    conf = os.path.join(work, "hostapd.conf")
    with open(conf, "w") as f:
        f.write(f"""driver=none
interface=eapgate0
logger_stdout=-1
logger_stdout_level=1
eap_server=1
eap_user_file={work}/users
ca_cert={certs}/ca.pem
server_cert={certs}/server.pem
private_key={certs}/server.key
radius_server_clients={work}/clients
radius_server_auth_port={port}
# small fragments so the certificate flight arrives in several EAP packets
fragment_size=400
""")
    log = open(os.path.join(work, "hostapd.log"), "w")
    proc = subprocess.Popen(["hostapd", conf], stdout=log, stderr=subprocess.STDOUT)
    time.sleep(0.6)
    return proc


def attrs_encode(pairs):
    out = b""
    for t, v in pairs:
        while True:
            chunk, v = v[:253], v[253:]
            out += bytes([t, len(chunk) + 2]) + chunk
            if not v or t != ATTR_EAP:
                break
    return out


def access_request(rid, user, eap, state):
    auth = os.urandom(16)
    pairs = [(ATTR_USER_NAME, user.encode()), (ATTR_EAP, eap)]
    if state is not None:
        pairs.append((ATTR_STATE, state))
    pairs.append((ATTR_MSG_AUTH, b"\0" * 16))
    body = attrs_encode(pairs)
    pkt = bytearray(struct.pack("!BBH", ACCESS_REQUEST, rid, 20 + len(body)) + auth + body)
    mac = hmac.new(SECRET, bytes(pkt), hashlib.md5).digest()
    pkt[-16:] = mac
    return bytes(pkt), auth


def attrs_decode(pkt):
    code, rid, length = struct.unpack("!BBH", pkt[:4])
    at, attrs = 20, []
    while at + 2 <= length:
        t, ln = pkt[at], pkt[at + 1]
        if ln < 2:
            break
        attrs.append((t, pkt[at + 2:at + ln]))
        at += ln
    return code, attrs


def mppe_decrypt(value, req_auth):
    salt, cipher = value[:2], value[2:]
    plain, prev = b"", req_auth + salt
    for i in range(0, len(cipher), 16):
        b = hashlib.md5(SECRET + prev).digest()
        block = cipher[i:i + 16]
        plain += bytes(x ^ y for x, y in zip(block, b))
        prev = block
    return plain[1:1 + plain[0]]


def mppe_keys(attrs, req_auth):
    keys = {}
    for t, v in attrs:
        if t == ATTR_VSA and struct.unpack("!I", v[:4])[0] == VENDOR_MS:
            keys[v[4]] = mppe_decrypt(v[6:6 + v[5] - 2], req_auth)
    return keys.get(MS_MPPE_RECV, b"") + keys.get(MS_MPPE_SEND, b"")


class Peer:
    def __init__(self, oracle, args):
        self.p = subprocess.Popen([oracle] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  text=True)

    def send(self, eap):
        self.p.stdin.write(eap.hex() + "\n")
        self.p.stdin.flush()
        return self.p.stdout.readline().split()

    def close(self):
        try:
            self.p.stdin.close()
        except BrokenPipeError:
            pass
        self.p.wait(timeout=5)


def converse(oracle, port, args, outer):
    """Returns (peer verdict words, RADIUS final code, MSK from the Accept)."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(3)
    peer = Peer(oracle, args)
    eap = bytes([2, 0, 0, 5 + len(outer), 1]) + outer.encode()  # Response/Identity, id 0
    state, rid, words, final, msk = None, 0, ["NONE"], None, b""
    for _ in range(MAX_ROUNDS):
        pkt, auth = access_request(rid, outer, eap, state)
        rid = (rid + 1) & 255
        sock.sendto(pkt, ("127.0.0.1", port))
        code, attrs = attrs_decode(sock.recv(4096))
        msg = b"".join(v for t, v in attrs if t == ATTR_EAP)
        state = next((v for t, v in attrs if t == ATTR_STATE), None)
        words = peer.send(msg) if msg else ["NOEAP"]
        if code != ACCESS_CHALLENGE:
            final = code
            msk = mppe_keys(attrs, auth) if code == ACCESS_ACCEPT else b""
            break
        if words[0] != "SEND":
            break
        eap = bytes.fromhex(words[1])
    peer.close()
    sock.close()
    return words, final, msk


def early_success(oracle, now):
    """A rogue AP answering the Identity with EAP-Success must not get the peer to 'connect'."""
    peer = Peer(oracle, ["peap", USER, PASSWORD, ANON, "0", now, "-", "-"])
    first = peer.send(bytes([1, 1, 0, 5, 1]))
    verdict = peer.send(bytes([3, 2, 0, 4]))
    peer.close()
    return first[0] == "SEND" and verdict[:2] == ["FAILURE", "4"], f"{first[:1]} {verdict}"


def server_pin(certs):
    """SHA-256 of the RADIUS server certificate's DER: what eapd pins on first use."""
    der = subprocess.run(["openssl", "x509", "-in", os.path.join(certs, "server.pem"), "-outform", "DER"],
                         check=True, capture_output=True).stdout
    return hashlib.sha256(der).hexdigest()


def main():
    oracle, certs = sys.argv[1], sys.argv[2]
    now = str(int(time.time()))
    ok = bad = 0

    def check(name, cond, info):
        nonlocal ok, bad
        if cond:
            ok += 1
            print(f"  OK    {name}")
        else:
            bad += 1
            print(f"  FAIL  {name}: {info}")

    def success(name, method, user, pw, verify="0", ca="-", sname="-", pin="-"):
        w, final, msk = converse(oracle, port, [method, user, pw, ANON, verify, now, ca, sname, pin],
                                 ANON)
        check(name, w[0] == "SUCCESS" and final == ACCESS_ACCEPT and len(msk) == 64
              and w[1] == msk.hex(), f"peer={w[:2]} radius={final} msk={msk.hex()[:16]}")

    def failure(name, method, user, pw, reason, verdict=None, verify="0", ca="-", sname="-",
                pin="-"):
        w, final, _ = converse(oracle, port, [method, user, pw, ANON, verify, now, ca, sname, pin],
                               ANON)
        good = w[0] == "FAILURE" and w[1] == str(reason) and final != ACCESS_ACCEPT
        if verdict is not None:
            good = good and len(w) > 2 and w[2] == str(verdict)
        check(name, good, f"peer={w} radius={final}")

    good, info = early_success(oracle, now)
    check("early EAP-Success without tunnel is refused", good, info)
    work = tempfile.mkdtemp(prefix="eapgate.")
    port = free_port()
    hostapd = start_hostapd(work, certs, port)
    try:
        ca = os.path.join(certs, "ca.pem")
        other = os.path.join(certs, "other.pem")
        success("PEAPv0/MSCHAPv2: MSK == MS-MPPE keys", "peap", USER, PASSWORD)
        failure("PEAP wrong password -> E=691", "peap", USER, "wrong", FAIL_PASSWORD)
        success("PEAP UTF-8 password", "peap", UTF8_USER, UTF8_PASSWORD)
        success("TTLS/PAP: MSK == MS-MPPE keys", "ttls", USER, PASSWORD)
        failure("TTLS wrong password -> rejected", "ttls", USER, "wrong", FAIL_REJECTED)
        success("PEAP verified against the right CA + name", "peap", USER, PASSWORD, "1", ca,
                SERVER_NAME)
        failure("PEAP refuses an unknown CA", "peap", USER, PASSWORD, FAIL_TLS, V_UNKNOWN_ISSUER,
                "1", other, SERVER_NAME)
        failure("PEAP refuses a wrong server name", "peap", USER, PASSWORD, FAIL_TLS, V_NAME, "1",
                ca, "evil.example")
        pin = server_pin(certs)
        wrong_pin = "00" * 32
        success("PEAP with the pinned server certificate", "peap", USER, PASSWORD, pin=pin)
        failure("PEAP refuses a server that does not match the pin", "peap", USER, PASSWORD,
                FAIL_UNTRUSTED, pin=wrong_pin)
        failure("TTLS refuses a pin mismatch before PAP is sent", "ttls", USER, PASSWORD,
                FAIL_UNTRUSTED, pin=wrong_pin)
    finally:
        hostapd.terminate()
        hostapd.wait(timeout=5)
        if bad and os.environ.get("VERBOSE"):
            print(open(os.path.join(work, "hostapd.log")).read()[-3000:])
        subprocess.run(["rm", "-rf", work])
    print(f"relay: {ok} ok, {bad} bad")
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
