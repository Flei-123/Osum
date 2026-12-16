"""Reference NtPasswordHash (MD4 over UTF-16LE, RFC 1320 / RFC 2759) for tools/eap/run.sh.

hashlib has no MD4 on OpenSSL 3, so this is a literal RFC 1320 implementation. It exists to
check non-ASCII passwords (umlauts, emoji = surrogate pairs), which have no published vector.
usage: python3 -I nthash_ref.py <password>   -> 32 hex digits
"""
import struct
import sys

MASK = 0xFFFFFFFF


def rotl(x, n):
    return ((x << n) | (x >> (32 - n))) & MASK


def md4(data):
    msg = data + b"\x80" + b"\0" * ((55 - len(data)) % 64) + struct.pack("<Q", len(data) * 8)
    h = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476]
    for off in range(0, len(msg), 64):
        x = struct.unpack("<16I", msg[off:off + 64])
        a, b, c, d = h
        for i in range(16):
            k, s = i, (3, 7, 11, 19)[i % 4]
            a, b, c, d = d, rotl((a + ((b & c) | (~b & d)) + x[k]) & MASK, s), b, c
        for i in range(16):
            k, s = (i % 4) * 4 + i // 4, (3, 5, 9, 13)[i % 4]
            a, b, c, d = d, rotl((a + ((b & c) | (b & d) | (c & d)) + x[k] + 0x5A827999) & MASK, s), b, c
        order = [0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15]
        for i in range(16):
            k, s = order[i], (3, 9, 11, 15)[i % 4]
            a, b, c, d = d, rotl((a + (b ^ c ^ d) + x[k] + 0x6ED9EBA1) & MASK, s), b, c
        h = [(v + w) & MASK for v, w in zip(h, (a, b, c, d))]
    return struct.pack("<4I", *h)


if __name__ == "__main__":
    assert md4(b"abc").hex() == "a448017aaf21d8525fc10ae87aa6729d"  # RFC 1320 A.5
    print(md4(sys.argv[1].encode("utf-8", "surrogateescape").decode("utf-8").encode("utf-16-le")).hex())
