"""EAP packet + EAP-MSCHAPv2 message layer against an independent model (RFC 3748 4, draft-kamath).

usage: python3 -I msg_check.py <oracle binary>     prints OK/FAIL lines and "RESULT pass=N fail=M"
"""
import random
import struct
import subprocess
import sys

ORACLE = sys.argv[1]
RFC_PEER = "21402324255E262A28295F2B3A337C7E"
RFC_NT = "82309ecd8d708b5ea08faa3981cd83544233114a3d85d6df"
RFC_AUTH = "407A5589115FD0D6209F510FE9C04566932CDA56"
results = []


def ask(*args):
    return subprocess.run([ORACLE, *args], stdout=subprocess.PIPE).stdout.decode().strip()


def check(name, got, want):
    results.append(got == want)
    print("  %s  %s%s" % ("OK  " if got == want else "FAIL", name, "" if got == want else ": got %r want %r" % (got, want)))


def model_parse(b):
    if len(b) < 4:
        return "FAIL"
    code, ident, length = b[0], b[1], struct.unpack(">H", b[2:4])[0]
    if code not in (1, 2, 3, 4) or length < 4 or length > len(b):
        return "FAIL"
    if code in (1, 2):
        return "FAIL" if length < 5 else "%d %d %d %d 5" % (code, ident, length, b[4])
    return "%d %d %d 0 4" % (code, ident, length)


def ms(op, ms_id, payload):
    return bytes([op, ms_id]) + struct.pack(">H", 4 + len(payload)) + payload


def eap_part():
    for name, b in [("identity request", bytes.fromhex("0101000501")), ("success", bytes.fromhex("03050004")),
                    ("failure", bytes.fromhex("04060004")), ("length past buffer", bytes.fromhex("0101000901")),
                    ("length below header", bytes.fromhex("01010003")), ("unknown code 5", bytes.fromhex("05010004")),
                    ("request without type", bytes.fromhex("01010004")), ("trailing octets ignored", bytes.fromhex("01020006190000"))]:
        check("eap parse: " + name, ask("pkt", b.hex(), "x"), model_parse(b))
    rnd = random.Random(2759)
    bad = 0
    for _ in range(300):
        b = bytes(rnd.randrange(256) if rnd.random() < 0.7 else rnd.choice([0, 1, 2, 3, 4, 5, 6])
                  for _ in range(rnd.randrange(0, 12)))
        if b and ask("pkt", b.hex(), "x") != model_parse(b):
            bad += 1
    check("eap parse: 300 random short packets equal the model", bad, 0)
    ident = b"anonymous@school.at"
    check("eap identity response", ask("ident", "7", ident.decode()),
          (bytes([2, 7]) + struct.pack(">H", 5 + len(ident)) + b"\x01" + ident).hex())
    check("eap nak offers PEAP (25)", ask("nak", "3", "25"), "020300060319")


def mschap_part():
    chal = bytes(range(16))
    good = ms(1, 9, bytes([16]) + chal + b"radius")
    check("challenge: ms-id + challenge", ask("mschal", good.hex(), "x"), "9 " + chal.hex())
    check("challenge: value-size 8 refused", ask("mschal", ms(1, 9, bytes([8]) + chal).hex(), "x"), "FAIL")
    check("challenge: ms-length past buffer refused", ask("mschal", good[:-3].hex(), "x"), "FAIL")
    check("challenge: success opcode refused", ask("mschal", ms(3, 9, bytes([16]) + chal).hex(), "x"), "FAIL")
    value = bytes.fromhex(RFC_PEER) + bytes(8) + bytes.fromhex(RFC_NT) + b"\0"
    check("response: layout (value-size 49, reserved 0, flags 0, user)",
          ask("msresp", "9", RFC_PEER, RFC_NT, "User"), ms(2, 9, bytes([49]) + value + b"User").hex())
    s = b"S=" + RFC_AUTH.encode() + b" M=Welcome"
    check("success: correct S= accepted", ask("mssucc", ms(3, 9, s).hex(), RFC_AUTH), "1")
    check("success: lower-case hex accepted", ask("mssucc", ms(3, 9, b"S=" + RFC_AUTH.lower().encode()).hex(), RFC_AUTH), "1")
    forged = bytearray(s)
    forged[41] = ord("0") if forged[41] != ord("0") else ord("1")
    check("success: last hex digit changed -> rejected (rogue AP)", ask("mssucc", ms(3, 9, bytes(forged)).hex(), RFC_AUTH), "0")
    check("success: non-hex digit rejected", ask("mssucc", ms(3, 9, b"S=G" + RFC_AUTH[1:].encode()).hex(), RFC_AUTH), "0")
    check("success: truncated S= rejected", ask("mssucc", ms(3, 9, s[:30]).hex(), RFC_AUTH), "0")
    check("success: missing S= rejected", ask("mssucc", ms(3, 9, b"M=" + RFC_AUTH.encode()).hex(), RFC_AUTH), "0")
    check("failure: E=691 (wrong password)", ask("msfail", ms(4, 9, b"E=691 R=1 C=00 V=3 M=bad").hex(), "x"), "691")
    check("failure: E=646 (restricted hours)", ask("msfail", ms(4, 9, b"E=646 R=0 V=3").hex(), "x"), "646")
    check("failure: no E= -> 0", ask("msfail", ms(4, 9, b"M=nope").hex(), "x"), "0")


eap_part()
mschap_part()
print("RESULT pass=%d fail=%d" % (sum(results), len(results) - sum(results)))
