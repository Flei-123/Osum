# SPDX-License-Identifier: GPL-2.0-only
"""Compares the output of oracle.fi with independent implementations."""
import hashlib
import struct
import subprocess
import sys

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

DATA = bytes((i * 131 + 17) & 255 for i in range(1000))
KEY = bytes((i * 7 + 3) & 255 for i in range(32))
NONCE = bytes((i * 11 + 5) & 255 for i in range(16))
LENGTHS = (0, 1, 63, 64, 65, 127, 128, 129, 200, 1000)
M32 = 0xFFFFFFFF


def rotl(v, n):
    return ((v << n) | (v >> (32 - n))) & M32


def quarter(x, a, b, c, d):
    for dst, add, src, bits in ((a, b, d, 16), (c, d, b, 12), (a, b, d, 8), (c, d, b, 7)):
        x[dst] = (x[dst] + x[add]) & M32
        x[src] = rotl(x[src] ^ x[dst], bits)


def hchacha20(key, nonce16):
    x = list(struct.unpack("<16I", b"expand 32-byte k" + key + nonce16))
    for _ in range(10):
        for i in range(4):
            quarter(x, i, 4 + i, 8 + i, 12 + i)
        for i in range(4):
            quarter(x, i, 4 + (i + 1) % 4, 8 + (i + 2) % 4, 12 + (i + 3) % 4)
    return struct.pack("<8I", *(x[:4] + x[12:]))


def md4(data):
    pad = data + b"\x80" + b"\0" * ((55 - len(data)) % 64) + struct.pack("<Q", 8 * len(data))
    h = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476]
    rounds = (
        (lambda b, c, d: (b & c) | (~b & d), 0, range(16), (3, 7, 11, 19)),
        (lambda b, c, d: (b & c) | (b & d) | (c & d), 0x5A827999,
         (0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15), (3, 5, 9, 13)),
        (lambda b, c, d: b ^ c ^ d, 0x6ED9EBA1,
         (0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15), (3, 9, 11, 15)),
    )
    for at in range(0, len(pad), 64):
        x = struct.unpack("<16I", pad[at:at + 64])
        a, b, c, d = h
        for fn, const, order, shifts in rounds:
            for i, k in enumerate(order):
                t = rotl((a + (fn(b, c, d) & M32) + x[k] + const) & M32, shifts[i % 4])
                a, b, c, d = d, t, b, c
        h = [(v + w) & M32 for v, w in zip(h, (a, b, c, d))]
    return struct.pack("<4I", *h)


def aes_block(klen, encrypt):
    cipher = Cipher(algorithms.AES(KEY[:klen]), modes.ECB())
    op = cipher.encryptor() if encrypt else cipher.decryptor()
    return op.update(DATA[:16])


def expected():
    for n in LENGTHS:
        data = DATA[:n]
        yield "sha256 %d" % n, hashlib.sha256(data).digest()
        yield "sha512 %d" % n, hashlib.sha512(data).digest()
        yield "sha384 %d" % n, hashlib.sha384(data).digest()
        yield "blake2s %d" % n, hashlib.blake2s(data).digest()
        yield "blake2b %d" % n, hashlib.blake2b(data).digest()
        yield "md4 %d" % n, md4(data)
        iv = struct.pack("<I", 7) + NONCE[:12]
        yield "chacha20 %d" % n, Cipher(algorithms.ChaCha20(KEY, iv), None).encryptor().update(data)
        yield "hchacha20 %d" % n, hchacha20(KEY, NONCE)
        yield "gcm %d" % n, AESGCM(KEY).encrypt(NONCE[:12], data, KEY[:20])
    for klen in (16, 32):
        yield "aes%d encrypt" % (klen * 8), aes_block(klen, True)
        yield "aes%d decrypt" % (klen * 8), aes_block(klen, False)


def expected_std():
    for n in LENGTHS:
        yield "std sha256 %d" % n, hashlib.sha256(DATA[:n]).digest()


def compare(oracle, want):
    run = subprocess.run([oracle], capture_output=True, timeout=120)
    got = run.stdout.decode().split("\n")
    wrong = [name for i, (name, ref) in enumerate(want)
             if i >= len(got) or got[i] != ref.hex()]
    if run.returncode != 0 or wrong:
        print("  FAIL  %d of %d values differ: %s" % (len(wrong), len(want), ", ".join(wrong[:8])))
        return 1
    print("  OK    %d values match the reference" % len(want))
    return 0


def main():
    return compare(sys.argv[1], list(expected())) | compare(sys.argv[2], list(expected_std()))


if __name__ == "__main__":
    sys.exit(main())
