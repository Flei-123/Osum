#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Writes the files the guest needs for a signed-in ordinary account into <outdir>.
import hashlib
import os
import struct
import sys

PASSWORD = b"geheim12"
SALT = bytes(range(8))
ITERATIONS = 1024
RED_BGRA = bytes((0, 0, 200, 255))
PICTURE_W, PICTURE_H = 64, 40
GREEN_BGRA = bytes((0, 200, 0, 255))


def shadow():
    key = hashlib.pbkdf2_hmac("sha256", PASSWORD, SALT, ITERATIONS, 32)
    record = "$osum1$%d$%s$%s" % (ITERATIONS, SALT.hex(), key.hex())
    return "tester:%s:1000:0:99999:7:::\nroot:%s:0:0:99999:7:::\n" % (record, record)


def picture(bgra):
    return b"OSYM" + struct.pack("<II", PICTURE_W, PICTURE_H) + bgra * (PICTURE_W * PICTURE_H)


def main(out):
    files = {"shadow": shadow().encode(), "autologin": b"tester\n", "red.osym": picture(RED_BGRA),
             "secret.osym": picture(GREEN_BGRA)}
    for name, data in files.items():
        with open(os.path.join(out, name), "wb") as handle:
            handle.write(data)


if __name__ == "__main__":
    main(sys.argv[1])
