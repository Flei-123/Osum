#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import binascii
import contextlib
import hashlib
import hmac as pyhmac
import io
import os
import random
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ORACLE = os.path.join(ROOT, ".probe", "syncoracle")

try:
    from nacl.bindings import (
        crypto_aead_xchacha20poly1305_ietf_encrypt as xenc,
        crypto_aead_xchacha20poly1305_ietf_decrypt as xdec,
    )
    HAS_SODIUM = True
except Exception:
    HAS_SODIUM = False

fails = []
count = 0
# every "random" input comes from this seed: a red run must reproduce
SEED = 20260830
inputs = hashlib.sha256()


def hx(b):
    return binascii.hexlify(b).decode() if b else "-"


def ask(lines):
    inputs.update("\n".join(lines).encode())
    p = subprocess.run([ORACLE], input="\n".join(lines) + "\n",
                       capture_output=True, text=True)
    if p.returncode != 0:
        print("  the oracle died, code %d: %s"
              % (p.returncode, p.stderr[:400]))
        sys.exit(1)
    out = p.stdout.split("\n")
    while out and out[-1] == "":
        out.pop()
    if len(out) != len(lines):
        print("  the oracle answered %d times to %d questions"
              % (len(out), len(lines)))
        sys.exit(1)
    return out


def eq(name, got, want):
    global count
    count += 1
    if got != want:
        fails.append("%s: %s != %s" % (name, str(got)[:80], str(want)[:80]))


def t_pbkdf2():
    q, w = [], []
    for pw, salt, it, dk in [(b"password", b"NaCl", 1, 64),
                             (b"passwd", b"salt", 4096, 32),
                             (b"", b"", 1, 32)]:
        q.append("pbkdf2 %s %s %d %d" % (hx(pw), hx(salt), it, dk))
        w.append(hashlib.pbkdf2_hmac("sha256", pw, salt, it, dk).hex())
    for _ in range(6):
        pw = random.randbytes(random.randint(0, 80))
        salt = random.randbytes(random.randint(0, 200))
        it = random.randint(1, 40)
        dk = random.randint(1, 200)
        q.append("pbkdf2 %s %s %d %d" % (hx(pw), hx(salt), it, dk))
        w.append(hashlib.pbkdf2_hmac("sha256", pw, salt, it, dk).hex())
    for name, got, want in zip(range(len(q)), ask(q), w):
        eq("pbkdf2/%d" % name, got, want)
    print("  PBKDF2-HMAC-SHA256: %d cases against hashlib" % len(q))


SALSA_IN = ("7e879a214f3ec9867ca940e641718f26baee555b8c61c1b50df846116dcd3b1d"
            "ee24f319df9b3d8514121e4b5ac5aa3276021d2909c74829edebc68db8b8c25e")
SALSA_OUT = ("a41f859c6608cc993b81cacb020cef05044b2181a2fd337dfd7b1c6396682f29"
             "b4393168e3c9e6bcfe6bc5b7a06d96bae424cc102c91745c24ad673dc7618f81")


def t_salsa():
    eq("salsa20/8 RFC 7914 §8", ask(["salsa " + SALSA_IN])[0], SALSA_OUT)
    print("  Salsa20/8: the test vector from RFC 7914 section 8")


def t_scrypt(full):
    cases = [(b"", b"", 16, 1, 1, 64),
              (b"password", b"NaCl", 1024, 8, 16, 64),
              (b"pleaseletmein", b"SodiumChloride", 16384, 8, 1, 64)]
    if full:
        cases.append((b"x" * 5, random.randbytes(16), 256, 8, 1, 32))
        cases.append((random.randbytes(9), random.randbytes(16), 512, 4, 2, 40))
    q = ["scrypt %s %s %d %d %d %d" % (hx(p), hx(s), N, r, P, dk)
         for (p, s, N, r, P, dk) in cases]
    got = ask(q)
    for (c, g) in zip(cases, got):
        w = hashlib.scrypt(c[0], salt=c[1], n=c[2], r=c[3], p=c[4],
                           dklen=c[5], maxmem=1 << 26).hex()
        eq("scrypt N=%d r=%d p=%d" % (c[2], c[3], c[4]), g, w)
    print("  scrypt: %d cases, including THREE of the four from RFC 7914 §12 "
          "(the fourth needs 1 GiB)" % len(cases))


def hkdf_ext(salt, ikm):
    return pyhmac.new(salt, ikm, hashlib.sha256).digest()


def hkdf_exp(prk, info, ln):
    t, o, i = b"", b"", 1
    while len(o) < ln:
        t = pyhmac.new(prk, t + info + bytes([i]), hashlib.sha256).digest()
        o += t
        i += 1
    return o[:ln]


def t_hkdf():
    cases = [
        (bytes.fromhex("0b" * 22), bytes.fromhex("000102030405060708090a0b0c"),
         bytes.fromhex("f0f1f2f3f4f5f6f7f8f9"), 42,
         "077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5",
         "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf"
         "34007208d5b887185865"),
        (bytes(range(0x50)), bytes(range(0x60, 0xb0)),
         bytes(range(0xb0, 0x100)), 82,
         "06a6b88c5853361a06104c9ceb35b45cef760014904671014a193f40c15fc244",
         "b11e398dc80327a1c8e7f78c596a49344f012eda2d4efad8a050cc4c19afa97c"
         "59045a99cac7827271cb41c65e590e09da3275600c2f09b8367793a9aca3db71"
         "cc30c58179ec3e87c14c01d5c1f3434f1d87"),
        (bytes.fromhex("0b" * 22), b"", b"", 42,
         "19ef24a32c717b167f33a91d6f648bdf96596776afdb6377ac434c1c293ccb04",
         "8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d"
         "9d201395faa4b61a96c8"),
    ]
    q = []
    for (ikm, salt, info, ln, prk, okm) in cases:
        q.append("hkdfext %s %s" % (hx(salt), hx(ikm)))
    got = ask(q)
    for (c, g) in zip(cases, got):
        eq("hkdf extract", g, c[4])
    q = ["hkdfexp %s %s %d" % (c[4], hx(c[2]), c[3]) for c in cases]
    got = ask(q)
    for (c, g) in zip(cases, got):
        eq("hkdf expand", g, c[5])
    q, w = [], []
    for _ in range(5):
        prk = random.randbytes(32)
        info = random.randbytes(random.randint(0, 40))
        ln = random.randint(1, 300)
        q.append("hkdfexp %s %s %d" % (hx(prk), hx(info), ln))
        w.append(hkdf_exp(prk, info, ln).hex())
    for (g, s) in zip(ask(q), w):
        eq("hkdf expand (random)", g, s)
    print("  HKDF-SHA256: RFC 5869 A.1/A.2/A.3 and 5 random cases")


def t_chain():
    pw = b"a passphrase for the key chain"
    salt = random.randbytes(16)
    N, r = 256, 8
    bundle = ask(["keys %s %s %d %d" % (hx(pw), hx(salt), N, r)])[0]
    mk = hashlib.scrypt(pw, salt=salt, n=N, r=r, p=1, dklen=32, maxmem=1 << 26)
    prk = hkdf_ext(salt, mk)
    eq("key bundle", bundle,
           hkdf_exp(prk, b"osum sync v1 unterkette", 160).hex())
    KI = bytes.fromhex(bundle[0:64])
    KN = bytes.fromhex(bundle[64:128])
    blk = random.randbytes(4096)
    n1 = ask(["name %s %s" % (hx(KN), hx(blk))])[0]
    eq("block name is HMAC(K_NAME, P)", n1,
           pyhmac.new(KN, blk, hashlib.sha256).hexdigest())
    n2 = ask(["naiv %s" % hx(blk)])[0]
    eq("the naive name is the bare SHA-256", n2,
           hashlib.sha256(blk).hexdigest())
    eq("and the two are NOT the same", n1 != n2, True)
    name = bytes.fromhex(n1)
    ct = ask(["seal %s %s %s" % (hx(KI), hx(name), hx(blk))])[0]
    if HAS_SODIUM:
        kb = pyhmac.new(KI, name, hashlib.sha256).digest()
        nc = pyhmac.new(KI, b"nonce" + name, hashlib.sha256).digest()[:24]
        eq("seal against libsodium", ct, xenc(blk, name, nc, kb).hex())
    eq("seal is 16 bytes longer", len(ct) // 2, 4096 + 16)
    eq("and opens again",
           ask(["open %s %s %s" % (hx(KI), hx(name), ct)])[0], blk.hex())
    bad = bytearray(bytes.fromhex(ct))
    bad[100] ^= 1
    eq("a flipped bit is rejected",
           ask(["open %s %s %s" % (hx(KI), hx(name), bad.hex())])[0], "FAIL")
    eq("a foreign name is rejected",
           ask(["open %s %s %s" % (hx(KI), hx(random.randbytes(32)), ct)])[0], "FAIL")
    ct2 = ask(["seal %s %s %s" % (hx(KI), hx(name), hx(blk))])[0]
    eq("same plaintext gives same ciphertext", ct, ct2)
    print("  the chain: bundle, names, seal%s"
          % (" (against libsodium)" if HAS_SODIUM else " (WITHOUT libsodium!)"))


def t_code():
    for _ in range(20):
        k = random.randbytes(32)
        code = bytes.fromhex(ask(["rcenc %s" % hx(k)])[0]).decode()
        eq("code is 65 characters", len(code), 65)
        eq("code has eleven groups", code.count("-"), 10)
        eq("code decodes back", ask(["rcdec %s" % hx(code.encode())])[0], k.hex())
        eq("lower case works too",
               ask(["rcdec %s" % hx(code.lower().encode())])[0], k.hex())
        i = random.choice([j for j in range(65) if code[j] != "-"])
        a = code[i]
        b = random.choice([c for c in "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
                           if c != a])
        mistyped = code[:i] + b + code[i + 1:]
        eq("a typo is noticed",
               ask(["rcdec %s" % hx(mistyped.encode())])[0], "FAIL")
    k = random.randbytes(32)
    code = bytes.fromhex(ask(["rcenc %s" % hx(k)])[0]).decode()
    positions = [j for j in range(65) if code[j] != "-"]
    eq("55 significant positions", len(positions), 55)
    typos, expected = [], 0
    for i in positions:
        for b in "0123456789ABCDEFGHJKMNPQRSTVWXYZ":
            if b == code[i]:
                continue
            typos.append("rcdec %s" % hx((code[:i] + b + code[i + 1:])
                                          .encode()))
            expected += 1
    accepted = [z for z in ask(typos) if z != "FAIL"]
    eq("no single typo is accepted (%d checked)" % expected,
           len(accepted), 0)
    print("  recovery code: 21 codes back and forth, "
          "20 random and %d exhaustive typos noticed" % expected)


def t_typo_collision():
    # The code carries 16 check bits, so a typo passes them with p = 2^-16.
    # What is guaranteed: the result is never the original key, and the
    # envelope AEAD then rejects it. This pair is one such collision.
    k = hashlib.sha256(b"osum recovery typo 15").digest()
    code = bytes.fromhex(ask(["rcenc %s" % hx(k)])[0]).decode()
    mistyped = code[:54] + "3" + code[55:]
    eq("collision vector changes one character", code != mistyped, True)
    got = ask(["rcdec %s" % hx(mistyped.encode())])[0]
    eq("collision passes the check", got != "FAIL", True)
    eq("and never yields the original key", got != k.hex(), True)
    mk, nn = random.randbytes(32), random.randbytes(24)
    env = ask(["hwrap %s %s %s" % (hx(k), hx(nn), hx(mk))])[0]
    eq("and the envelope rejects the wrong key",
       ask(["hopen %s %s %s" % (got, hx(nn), env)])[0], "FAIL")
    print("  recovery code: a check collision is stopped by the envelope")


def t_envelope():
    for _ in range(5):
        mk, ek, nn = random.randbytes(32), random.randbytes(32), random.randbytes(24)
        h = ask(["hwrap %s %s %s" % (hx(ek), hx(nn), hx(mk))])[0]
        if HAS_SODIUM:
            eq("envelope against libsodium", h,
                   xenc(mk, b"osum sync v1 huelle", nn, ek).hex())
        eq("envelope is 48 bytes", len(h) // 2, 48)
        eq("envelope opens", ask(["hopen %s %s %s" % (hx(ek), hx(nn), h)])[0],
               mk.hex())
        eq("wrong wrapping key -> no",
               ask(["hopen %s %s %s" % (hx(random.randbytes(32)), hx(nn), h)])[0],
               "FAIL")
    print("  the envelope: 5 rounds, each with its control run")


def run_all(full):
    """Runs every group from the seed and returns the digest of all inputs."""
    global inputs
    random.seed(SEED)
    inputs = hashlib.sha256()
    t_pbkdf2()
    t_salsa()
    t_scrypt(full)
    t_hkdf()
    t_chain()
    t_code()
    t_typo_collision()
    t_envelope()
    return inputs.hexdigest()


if __name__ == "__main__":
    full = "--short" not in sys.argv
    if not os.path.exists(ORACLE):
        print("  the oracle is missing: %s" % ORACLE)
        sys.exit(1)
    if not HAS_SODIUM:
        print("  NOTE: PyNaCl is missing -- the AEAD is NOT checked against "
              "libsodium")
    first = run_all(full)
    # second pass: fails as soon as a group draws unseeded randomness
    with contextlib.redirect_stdout(io.StringIO()):
        second = run_all(full)
    eq("the inputs are the same on every run", second, first)
    if fails:
        print("  %d of %d assertions FAILED:" % (len(fails), count))
        for f in fails[:12]:
            print("    " + f)
        sys.exit(1)
    print("  inputs: %s, identical in two passes" % first[:16])
    print("%d assertions, 0 failures" % count)
