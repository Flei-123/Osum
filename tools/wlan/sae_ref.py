#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/sae_ref.py -- independent SAE (group 19) reference model in
# plain Python integers, checked against IEEE 802.11-2020 Annex J.10 (the
# vectors hostapd's sae_tests() uses). The gate tools/wlan/sae.sh compares
# lib/wlan/sae*.fi against the lines this program prints.
import hashlib
import hmac
import sys

P = 0xffffffff00000001000000000000000000000000ffffffffffffffffffffffff
N = 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551
A = P - 3
B = 0x5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b
Z = P - 10  # RFC 9380 SSWU constant for P-256


def be(v, n=32):
    return v.to_bytes(n, "big")


def prf_bits(key, label, ctx, bits):
    out = b""
    i = 1
    while len(out) * 8 < bits:
        out += hmac.new(key, i.to_bytes(2, "little") + label + ctx
                        + bits.to_bytes(2, "little"), hashlib.sha256).digest()
        i += 1
    return out[:bits // 8]


def hkdf_expand(prk, info, n):
    out, t, i = b"", b"", 1
    while len(out) < n:
        t = hmac.new(prk, t + info + bytes([i]), hashlib.sha256).digest()
        out += t
        i += 1
    return out[:n]


def add(p1, p2):
    if p1 is None:
        return p2
    if p2 is None:
        return p1
    (x1, y1), (x2, y2) = p1, p2
    if x1 == x2 and (y1 + y2) % P == 0:
        return None
    if p1 == p2:
        lam = (3 * x1 * x1 + A) * pow(2 * y1, -1, P) % P
    else:
        lam = (y2 - y1) * pow(x2 - x1, -1, P) % P
    x3 = (lam * lam - x1 - x2) % P
    return (x3, (lam * (x1 - x3) - y1) % P)


def mul(k, pt):
    r = None
    for bit in bin(k)[2:]:
        r = add(r, r)
        if bit == "1":
            r = add(r, pt)
    return r


def rhs(x):
    return (x * x * x + A * x + B) % P


def is_square(v):
    return pow(v, (P - 1) // 2, P) in (0, 1)


def sqrt(v):
    return pow(v, (P + 1) // 4, P)


def addrs_maxmin(a1, a2):
    return a1 + a2 if a1 > a2 else a2 + a1


def pwe_hnp(a1, a2, pw):
    key = addrs_maxmin(a1, a2)
    found = None
    for counter in range(1, 41):
        seed = hmac.new(key, pw + bytes([counter]), hashlib.sha256).digest()
        x = int.from_bytes(prf_bits(seed, b"SAE Hunting and Pecking", be(P), 256), "big")
        if x < P and is_square(rhs(x)) and found is None:
            found = (x, seed[31] & 1)
    x, odd = found
    y = sqrt(rhs(x))
    if y & 1 != odd:
        y = P - y
    return (x, y)


def sswu(u):
    tv = (Z * Z * pow(u, 4, P) + Z * u * u) % P
    tv1 = pow(tv, P - 2, P)
    x1 = (-B * pow(A, P - 2, P) * (1 + tv1)) % P if tv1 else B * pow(Z * A, P - 2, P) % P
    x2 = Z * u * u * x1 % P
    x = x1 if is_square(rhs(x1)) else x2
    y = sqrt(rhs(x))
    if (u & 1) != (y & 1):
        y = P - y
    return (x, y)


def pt_h2e(ssid, pw, pwid):
    seed = hmac.new(ssid, pw + pwid, hashlib.sha256).digest()
    u1 = int.from_bytes(hkdf_expand(seed, b"SAE Hash to Element u1 P1", 48), "big") % P
    u2 = int.from_bytes(hkdf_expand(seed, b"SAE Hash to Element u2 P2", 48), "big") % P
    return add(sswu(u1), sswu(u2))


def pwe_h2e(pt, a1, a2):
    val = hmac.new(bytes(32), addrs_maxmin(a1, a2), hashlib.sha256).digest()
    v = int.from_bytes(val, "big") % (N - 1) + 1
    return mul(v, pt)


def commit(pwe, rand, mask):
    scalar = (rand + mask) % N
    ex, ey = mul(mask, pwe)
    return scalar, (ex, (P - ey) % P)


def keys(pwe, rand, scalar, peer_scalar, peer_elem, salt=bytes(32)):
    k = add(mul(peer_scalar, pwe), peer_elem)
    kx = mul(rand, k)[0]
    seed = hmac.new(salt, be(kx), hashlib.sha256).digest()
    ctx = be((scalar + peer_scalar) % N)
    kp = prf_bits(seed, b"SAE KCK and PMK", ctx, 512)
    return kp[:32], kp[32:], ctx[:16]


def confirm(kck, sc, scalar, elem, peer_scalar, peer_elem):
    msg = sc.to_bytes(2, "little") + be(scalar) + be(elem[0]) + be(elem[1])
    msg += be(peer_scalar) + be(peer_elem[0]) + be(peer_elem[1])
    return hmac.new(kck, msg, hashlib.sha256).digest()


AP_MASK = int("3b1f0c5e7a92d4e86b0f1a2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60", 16)


def pair(a1, a2, rand, mask, ap_pw):
    sta_pwe = pwe_hnp(a1, a2, b"mekmitasdigoat")
    ap_pwe = pwe_hnp(a2, a1, ap_pw)
    s1, e1 = commit(sta_pwe, rand, mask)
    s2, e2 = commit(ap_pwe, mask, AP_MASK)
    kck1, pmk1, _ = keys(sta_pwe, rand, s1, s2, e2)
    kck2, pmk2, _ = keys(ap_pwe, mask, s2, s1, e1)
    ap_ok = confirm(kck2, 1, s1, e1, s2, e2) == confirm(kck1, 1, s1, e1, s2, e2)
    sta_ok = confirm(kck1, 1, s2, e2, s1, e1) == confirm(kck2, 1, s2, e2, s1, e1)
    return bytes([1, 1, ap_ok, sta_ok, pmk1 == pmk2])


def main():
    a1 = bytes.fromhex("4d3f2fffe387")
    a2 = bytes.fromhex("a5d8aa958e3c")
    rand = int("992465fd3daa3c60aa6565b7f62a2a7f2e12dd12f198faf4fbed89d7ff1ace94", 16)
    mask = int("9507a90f777a044d6a0830b91ea3d5dd70bece44e1acffb86983b5e1bf9fb322", 16)
    peer = bytes.fromhex(
        "591b96f3397fb945100848e7b550543b6720d88337ee93fc49fd6df7e08b5223"
        "e71b9bb048d3873f20556953a96c91536fd8ee6ca9b4a68a148b056a909be03e"
        "83ae208f60f8ef5537858074db06687032399862999b511e0a1552a5fea317c2")
    pwe = pwe_hnp(a1, a2, b"mekmitasdigoat")
    scalar, elem = commit(pwe, rand, mask)
    ps = int.from_bytes(peer[:32], "big")
    pe = (int.from_bytes(peer[32:64], "big"), int.from_bytes(peer[64:], "big"))
    kck, pmk, pmkid = keys(pwe, rand, scalar, ps, pe)
    pt = pt_h2e(b"byteme", b"mekmitasdigoat", b"psk4internet")
    pwe2 = pwe_h2e(pt, bytes.fromhex("00095b66ec1e"), bytes.fromhex("000b6bd90246"))
    hdr = lambda seq, status: (3).to_bytes(2, "little") + seq.to_bytes(2, "little") + status.to_bytes(2, "little")
    commit_fields = (19).to_bytes(2, "little") + be(scalar) + be(elem[0]) + be(elem[1])
    conf = confirm(kck, 1, scalar, elem, ps, pe)
    out = [
        ("hnp_pwe", be(pwe[0]) + be(pwe[1])),
        ("commit_ok", b""),
        ("scalar", be(scalar)),
        ("element", be(elem[0]) + be(elem[1])),
        ("peer_ok", b""),
        ("kck", kck), ("pmk", pmk), ("pmkid", pmkid), ("confirm", conf),
        ("commit_frame", hdr(1, 0) + commit_fields),
        ("parse_ok", b""), ("parse_short_rejected", b""), ("parse_trailing_rejected", b""),
        ("commit_token_h2e", hdr(1, 126) + commit_fields + bytes.fromhex("ff055ddeadbeef")),
        ("confirm_frame", hdr(2, 0) + (1).to_bytes(2, "little") + conf),
        ("own_confirm_rejected", b""),
        ("off_curve_rejected", b""),
        ("reflection_rejected", b""),
        ("h2e_pt", be(pt[0]) + be(pt[1])),
        ("h2e_pwe", be(pwe2[0]) + be(pwe2[1])),
        ("pair_right_password", pair(a1, a2, rand, mask, b"mekmitasdigoat")),
        ("pair_wrong_password", pair(a1, a2, rand, mask, b"mekmitasdigoaT")),
    ]
    for tag, val in out:
        print(tag + (" " + val.hex() if val else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
