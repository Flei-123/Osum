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
# wlanfail.reason values (lib/wlanfail/reason.fi)
FAIL_PASSWORD, FAIL_REJECTED, FAIL_PIN_MISMATCH, FAIL_NO_METHOD = 2, 5, 6, 9
FAIL_IDENTITY = 27
FAIL_CERT_UNKNOWN, FAIL_CERT_UNTRUSTED, FAIL_CERT_NAME, FAIL_CERT_EXPIRED, FAIL_CERT_CLOCK = 10, 11, 12, 13, 14
V_EXPIRED, V_NAME, V_UNKNOWN_ISSUER = 2, 4, 5
TYPE_PEAP, TYPE_TTLS = 25, 21
YEAR = 365 * 86400
TTLS_ONLY_OUTER = "ttlsonly@htl.test"
MAX_ROUNDS = 60


def free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def phase2_line(user, password):
    return f'"{user}" MSCHAPV2,TTLS-PAP,TTLS-MSCHAPV2 "{password}" [2]\n'


DEFAULT_USERS = (f'"{TTLS_ONLY_OUTER}" TTLS\n* PEAP,TTLS\n'
                 + phase2_line(USER, PASSWORD) + phase2_line(UTF8_USER, UTF8_PASSWORD))


def start_hostapd(work, certs, port, users=DEFAULT_USERS, server_cert="server.pem",
                  # small fragments so the certificate flight arrives in several EAP packets
                  extra="fragment_size=400\n"):
    with open(os.path.join(work, "users"), "w", encoding="utf-8") as f:
        f.write(users)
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
server_cert={certs}/{server_cert}
private_key={certs}/server.key
radius_server_clients={work}/clients
radius_server_auth_port={port}
{extra}""")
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
        words = self.p.stdout.readline().split()
        self.info = ""
        if words and words[0] == "FAILURE":
            self.info = self.p.stdout.readline().strip()[len("INFO "):]
        return words

    def close(self):
        try:
            self.p.stdin.close()
        except BrokenPipeError:
            pass
        self.p.wait(timeout=5)


def converse(oracle, port, args, outer=None):
    """Returns (peer verdict words, RADIUS final code, MSK from the Accept).
    Without `outer` the peer itself answers the Identity request, as on the air."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(3)
    peer = Peer(oracle, args)
    if outer is None:
        eap = bytes.fromhex(peer.send(bytes([1, 0, 0, 5, 1]))[1])
        outer = eap[5:].decode()
    else:
        eap = bytes([2, 0, 0, 5 + len(outer), 1]) + outer.encode()  # Response/Identity, id 0
    state, rid, words, final, msk = None, 0, ["NONE"], None, b""
    peer.info = ""
    packets = [(True, eap)]
    for _ in range(MAX_ROUNDS):
        pkt, auth = access_request(rid, outer, eap, state)
        rid = (rid + 1) & 255
        sock.sendto(pkt, ("127.0.0.1", port))
        code, attrs = attrs_decode(sock.recv(4096))
        msg = b"".join(v for t, v in attrs if t == ATTR_EAP)
        state = next((v for t, v in attrs if t == ATTR_STATE), None)
        words = peer.send(msg) if msg else ["NOEAP"]
        if msg:
            packets.append((False, msg))
        if code != ACCESS_CHALLENGE:
            final = code
            msk = mppe_keys(attrs, auth) if code == ACCESS_ACCEPT else b""
            break
        if words[0] != "SEND":
            break
        eap = bytes.fromhex(words[1])
        packets.append((True, eap))
    converse.info = peer.info
    converse.packets = packets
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


def hello(kind, flags, rid=2):
    """EAP Request of `kind` with a TLS-method flags octet (0x20 = Start)."""
    return bytes([1, rid, 0, 6, kind, flags]).hex()


def auto_cases(success, failure, scripted, ca, other, pin, now):
    """Automatic method, trust-on-first-use prompt, cert verdicts and Nak behaviour."""
    ident = bytes([1, 1, 0, 5, 1]).hex()
    sends = lambda t: (lambda a: a[0] == "SEND" and bytes.fromhex(a[1])[4] == t)
    nak = lambda hexs: (lambda a: a[0] == "SEND" and a[1] == hexs)
    auto = ["auto", USER, PASSWORD, ANON, "0", str(now), "-", "-"]
    success("auto: server proposes PEAP -> PEAP, MSK == MS-MPPE keys", "auto", USER, PASSWORD,
            used=TYPE_PEAP)
    success("auto: server proposes TTLS only -> TTLS, MSK == MS-MPPE keys", "auto", USER, PASSWORD,
            outer=TTLS_ONLY_OUTER, used=TYPE_TTLS)
    scripted("auto: PEAP Start is accepted", auto, [ident, hello(25, 0x20)],
             [lambda a: a[0] == "SEND", sends(TYPE_PEAP)])
    scripted("auto: TTLS Start is accepted", auto, [ident, hello(21, 0x20)],
             [lambda a: a[0] == "SEND", sends(TYPE_TTLS)])
    scripted("auto: unsupported type (MD5) is Nak'd with PEAP and TTLS", auto,
             [ident, bytes([1, 2, 0, 6, 4, 0]).hex()], [lambda a: a[0] == "SEND", nak("02020007031915")])
    scripted("fixed PEAP: TTLS request is Nak'd with PEAP only", ["peap"] + auto[1:],
             [ident, hello(21, 0x20)], [lambda a: a[0] == "SEND", nak("020200060319")])
    scripted("Nak then EAP-Failure = no common method, server offered MD5(4)", auto,
             [ident, bytes([1, 2, 0, 6, 4, 0]).hex(), bytes([4, 3, 0, 4]).hex()],
             [lambda a: a[0] == "SEND", lambda a: a[0] == "SEND",
              lambda a: a[:2] == ["FAILURE", str(FAIL_NO_METHOD)] and a[-1] == "4"])
    scripted("EAP-Failure right after the Identity = outer identity refused, password not checked", auto,
             [ident, bytes([4, 1, 0, 4]).hex()],
             [lambda a: a[0] == "SEND", lambda a: a[:2] == ["FAILURE", str(FAIL_IDENTITY)] and a[-1] == "-"])
    failure("first contact (no CA, no pin) stops before the credentials: cert-unknown", "auto", USER,
            PASSWORD, FAIL_CERT_UNKNOWN, ask="1", info="radius.htl.test | HTL Gate CA")
    failure("first contact over TTLS stops before PAP is sent", "ttls", USER, PASSWORD,
            FAIL_CERT_UNKNOWN, ask="1")
    success("first contact accepted: the shown fingerprint as pin connects", "auto", USER, PASSWORD,
            pin=pin, ask="1", used=TYPE_PEAP)
    success("a configured CA never asks", "auto", USER, PASSWORD, "1", ca, SERVER_NAME, ask="1",
            used=TYPE_PEAP)
    failure("pinned certificate changed: pin-mismatch (not cert-unknown)", "auto", USER, PASSWORD,
            FAIL_PIN_MISMATCH, pin="00" * 32, ask="1")
    failure("expired certificate: cert-expired", "auto", USER, PASSWORD, FAIL_CERT_EXPIRED, V_EXPIRED,
            "1", ca, SERVER_NAME, at=int(now) + 2 * YEAR)
    failure("device clock before the certificate: cert-clock", "auto", USER, PASSWORD, FAIL_CERT_CLOCK,
            verify="1", ca=ca, sname=SERVER_NAME, at=int(now) - 2 * YEAR)
    failure("auto: wrong password over PEAP -> E=691", "auto", USER, "wrong", FAIL_PASSWORD)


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

    def args_for(method, user, pw, verify, ca, sname, pin, ask, at):
        return [method, user, pw, ANON, verify, str(at if at is not None else now), ca, sname, pin, ask]

    def success(name, method, user, pw, verify="0", ca="-", sname="-", pin="-", ask="0", outer=ANON,
                used=None):
        w, final, msk = converse(oracle, port, args_for(method, user, pw, verify, ca, sname, pin, ask,
                                                        None), outer)
        good = (w[0] == "SUCCESS" and final == ACCESS_ACCEPT and len(msk) == 64 and w[1] == msk.hex()
                and (used is None or w[2] == str(used)))
        check(name, good, f"peer={w[:3]} radius={final} msk={msk.hex()[:16]}")

    def failure(name, method, user, pw, reason, verdict=None, verify="0", ca="-", sname="-",
                pin="-", ask="0", at=None, info=None):
        w, final, _ = converse(oracle, port, args_for(method, user, pw, verify, ca, sname, pin, ask, at),
                               ANON)
        good = w[0] == "FAILURE" and w[1] == str(reason) and final != ACCESS_ACCEPT
        if verdict is not None:
            good = good and len(w) > 2 and w[2] == str(verdict)
        if info is not None:
            good = good and converse.info == info
        check(name, good, f"peer={w} info={converse.info!r} radius={final}")

    def scripted(name, args, steps, want):
        """Fake EAP server: `steps` are EAP packets (hex); `want` checks each peer answer line."""
        peer = Peer(oracle, args)
        answers = [peer.send(bytes.fromhex(x)) for x in steps]
        peer.close()
        good = len(answers) == len(want) and all(f(a) for f, a in zip(want, answers))
        check(name, good, f"answers={answers}")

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
        success("TTLS/MSCHAPv2: MSK == MS-MPPE keys", "ttls-mschapv2", USER, PASSWORD)
        success("TTLS/MSCHAPv2 UTF-8 password", "ttls-mschapv2", UTF8_USER, UTF8_PASSWORD)
        failure("TTLS/MSCHAPv2 wrong password -> rejected", "ttls-mschapv2", USER, "wrong", FAIL_REJECTED)
        success("PEAP verified against the right CA + name", "peap", USER, PASSWORD, "1", ca,
                SERVER_NAME)
        failure("PEAP refuses an unknown CA: reason cert-untrusted", "peap", USER, PASSWORD,
                FAIL_CERT_UNTRUSTED, V_UNKNOWN_ISSUER,
                "1", other, SERVER_NAME)
        failure("PEAP refuses a wrong server name: reason cert-name", "peap", USER, PASSWORD,
                FAIL_CERT_NAME, V_NAME, "1",
                ca, "evil.example")
        pin = server_pin(certs)
        wrong_pin = "00" * 32
        success("PEAP with the pinned server certificate", "peap", USER, PASSWORD, pin=pin)
        failure("PEAP refuses a server that does not match the pin", "peap", USER, PASSWORD,
                FAIL_PIN_MISMATCH, pin=wrong_pin)
        failure("TTLS refuses a pin mismatch before PAP is sent", "ttls", USER, PASSWORD,
                FAIL_PIN_MISMATCH, pin=wrong_pin)
        auto_cases(success, failure, scripted, ca, other, pin, now)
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
