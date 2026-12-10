"""RSN AKM suite sets -> security class of lib/wlan/beacon.fi (called from tools/wlan/vektoren.py).

Takes the real WPA2 beacon from the capture, swaps its RSN element for one with the given AKM
suites and asks the oracle which class the parser picks. 802.1X-only networks must come out as
SELF_ENTERPRISE (8), never as WPA2 (3): the UI would otherwise try a PSK that can never work.
"""

OPEN, WPA2, MIXED, WPA3, OWE, ENTERPRISE = 0, 3, 4, 5, 6, 8
FIXED_FIELDS_END = 24 + 12
RSN_ID = 48

# (AKM suite numbers, expected class, name)
CASES = [
    ([1], ENTERPRISE, "802.1X"),
    ([5], ENTERPRISE, "802.1X-SHA256"),
    ([3, 1], ENTERPRISE, "FT-802.1X + 802.1X"),
    ([12], ENTERPRISE, "Suite B 192 (WPA3-Enterprise)"),
    ([1, 2], WPA2, "802.1X + PSK (PSK works)"),
    ([2], WPA2, "PSK"),
    ([8], WPA3, "SAE"),
    ([2, 8], MIXED, "PSK + SAE"),
    ([18], OWE, "OWE"),
]


def rsn_body(akms):
    body = bytearray([1, 0, 0x00, 0x0F, 0xAC, 4, 1, 0, 0x00, 0x0F, 0xAC, 4])
    body += bytes([len(akms), 0])
    for a in akms:
        body += bytes([0x00, 0x0F, 0xAC, a])
    body += bytes([0, 0])
    return bytes(body)


def with_rsn(beacon_hex, akms):
    raw = bytes.fromhex(beacon_hex)
    out = bytearray(raw[:FIXED_FIELDS_END])
    at = FIXED_FIELDS_END
    while at + 2 <= len(raw):
        eid, n = raw[at], raw[at + 1]
        if eid == RSN_ID:
            body = rsn_body(akms)
            out += bytes([RSN_ID, len(body)]) + body
        else:
            out += raw[at:at + 2 + n]
        at += 2 + n
    return out.hex()


def part_rsn_classes(beacon_hex, ask, equal):
    print()
    print("== 7b. RSN AKM suites -> security class (enterprise is never WPA2) ==")
    rows = ["beacon " + with_rsn(beacon_hex, akms) for akms, _, _ in CASES]
    answers = ask(rows)
    for (akms, want, name), answer in zip(CASES, answers):
        fields = dict(x.split("=", 1) for x in answer.split(" ") if "=" in x)
        equal("AKM %s (%s): class" % (akms, name), fields.get("sich"), str(want))
