#!/usr/bin/env python3
import struct
import sys

HEADER_LEN = 644
OP_WRITE_BOOT_PARAMS = 0xFC0E
OP_FILLER = 0xFC8B
BOOT_PARAM = 0x00A1B2C3
FILLER_PLENS = (1, 5, 9, 33, 101, 253, 253, 253, 17, 61, 125, 253)
REPEATS = 14


def command(op, params):
    return struct.pack('<HB', op, len(params)) + params


def build():
    header = bytes((i * 7 + 3) & 255 for i in range(HEADER_LEN))
    body = command(OP_WRITE_BOOT_PARAMS, struct.pack('<I', BOOT_PARAM) + b'\0')
    for round_no in range(REPEATS):
        for plen in FILLER_PLENS:
            body += command(OP_FILLER, bytes((round_no + k * 3) & 255 for k in range(plen)))
    return header + body


if __name__ == '__main__':
    out = sys.argv[1]
    blob = build()
    with open(out, 'wb') as fh:
        fh.write(blob)
