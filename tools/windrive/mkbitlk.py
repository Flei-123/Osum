#!/usr/bin/env python3
"""Puts an own plaintext volume into a BitLocker image made by Windows (cryptsetup test data).

Metadata, protectors and recovery password stay Windows' own; only the data is re-encrypted with the volume key,
so the guest test reads a real BitLocker header and a real file system behind it. AES-XTS images only.

usage: mkbitlk.py <windows image> <plaintext volume> <out> <key hex> <header offset> <header bytes>
"""
import sys
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

SECTOR = 512


def encrypt(key, number, data):
    tweak = number.to_bytes(16, "little")
    return Cipher(algorithms.AES(key), modes.XTS(tweak)).encryptor().update(data)


def main():
    image, plain, out, key_hex, header_offset, header_bytes = sys.argv[1:]
    key = bytes.fromhex(key_hex)[:32]  # XTS-128: two 16-byte halves
    header_offset, header_bytes = int(header_offset), int(header_bytes)
    volume = bytearray(open(image, "rb").read())
    data = open(plain, "rb").read()
    first_metadata = int.from_bytes(volume[176:184], "little")
    if len(data) > first_metadata:
        sys.exit("plaintext volume would run into the BitLocker metadata")
    for at in range(0, len(data), SECTOR):
        physical = header_offset + at if at < header_bytes else at
        volume[physical:physical + SECTOR] = encrypt(key, physical // SECTOR, data[at:at + SECTOR])
    open(out, "wb").write(volume)


if __name__ == "__main__":
    main()
